import Foundation
import Network
import Darwin

final class NetworkScanner: NSObject, NetServiceDelegate, @unchecked Sendable {
    private var browser: NWBrowser?
    private var resolvingServices: [NetService] = []
    private var foundMap: [String: DiscoveredServer] = [:]
    private var onUpdateHandler: (([DiscoveredServer]) -> Void)?
    private var _isCancelled = false
    private let lock = NSLock()

    private var isCancelled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _isCancelled
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _isCancelled = newValue
        }
    }

    private func resetFound() {
        lock.lock()
        defer { lock.unlock() }
        foundMap.removeAll()
    }

    func stop() {
        isCancelled = true
        browser?.cancel()
        browser = nil
        DispatchQueue.main.async { [weak self] in
            self?.resolvingServices.forEach { $0.stop() }
            self?.resolvingServices.removeAll()
        }
    }

    func scan(onUpdate: @escaping ([DiscoveredServer]) -> Void) async -> [DiscoveredServer] {
        stop()
        isCancelled = false
        resetFound()
        onUpdateHandler = onUpdate

        await startBonjour()

        let prefix = detectIPv4Prefix()
        if let prefix = prefix {
            await scanSubnet(prefix: prefix)
        } else {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
        }

        // Brief grace period for late mDNS resolve callbacks
        try? await Task.sleep(nanoseconds: 500_000_000)
        stop()
        return snapshotSorted()
    }

    @MainActor
    private func startBonjour() {
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_smb._tcp", domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self = self, !self.isCancelled else { return }
            for result in results {
                if case .service(let name, let type, let domain, _) = result.endpoint {
                    let exists = self.resolvingServices.contains {
                        $0.name == name && $0.type == type && $0.domain == domain
                    }
                    if !exists {
                        let ns = NetService(domain: domain, type: type, name: name)
                        ns.delegate = self
                        self.resolvingServices.append(ns)
                        ns.resolve(withTimeout: 3.0)
                    }
                }
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard !isCancelled, let addresses = sender.addresses else { return }
        var ipv4: String?
        var fallbackHost: String?

        for data in addresses {
            data.withUnsafeBytes { raw in
                guard let sa = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self) else { return }
                var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let rc = getnameinfo(
                    sa,
                    socklen_t(data.count),
                    &hostBuf,
                    socklen_t(hostBuf.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if rc == 0 {
                    let ip = String(cString: hostBuf)
                    if sa.pointee.sa_family == sa_family_t(AF_INET) {
                        if ipv4 == nil { ipv4 = ip }
                    } else if fallbackHost == nil {
                        fallbackHost = ip
                    }
                }
            }
        }

        guard let host = ipv4 ?? fallbackHost else { return }
        let display = sender.name.isEmpty ? host : sender.name
        upsertServer(DiscoveredServer(host: host, displayName: display, source: "mDNS"))
    }

    private func upsertServer(_ server: DiscoveredServer) {
        lock.lock()
        // Prefer mDNS entry over raw port-scan entry for the same IP
        if let existing = foundMap[server.host], existing.source == "mDNS", server.source != "mDNS" {
            lock.unlock()
            return
        }
        foundMap[server.host] = server
        let sorted = foundMap.values.sorted { $0.host < $1.host }
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.onUpdateHandler?(sorted)
        }
    }

    private func snapshotSorted() -> [DiscoveredServer] {
        lock.lock()
        defer { lock.unlock() }
        return foundMap.values.sorted { $0.host < $1.host }
    }

    private func scanSubnet(prefix: String) async {
        let queue = DispatchQueue(label: "smb.scanner", attributes: .concurrent)
        let semaphore = DispatchSemaphore(value: 24)
        let group = DispatchGroup()

        for octet in 1...254 {
            if isCancelled { break }
            let ip = "\(prefix).\(octet)"
            group.enter()
            queue.async { [weak self] in
                defer { group.leave() }
                semaphore.wait()
                defer { semaphore.signal() }
                guard let self = self, !self.isCancelled else { return }
                if Self.isPortOpen(ip: ip, port: 445, timeoutMs: 220) {
                    self.upsertServer(DiscoveredServer(host: ip, displayName: ip, source: "SMB(445)"))
                }
            }
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            group.notify(queue: .global()) {
                continuation.resume()
            }
        }
    }

    private static func isPortOpen(ip: String, port: UInt16, timeoutMs: Int32) -> Bool {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return false }

        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let pRes = Darwin.poll(&pfd, 1, timeoutMs)
        if pRes <= 0 { return false }

        var soErr: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(sock, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
        return soErr == 0
    }

    private func detectIPv4Prefix() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            if (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == sa_family_t(AF_INET) {
                var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostBuf)
                    let parts = ip.split(separator: ".")
                    if parts.count == 4 && isPrivateIPv4(ip) {
                        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
                        let ifName = String(cString: current.pointee.ifa_name)
                        if ifName == "en0" {
                            return prefix
                        }
                        if fallback == nil {
                            fallback = prefix
                        }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }

    private func isPrivateIPv4(_ ip: String) -> Bool {
        if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") { return true }
        let parts = ip.split(separator: ".")
        if parts.count == 4, parts[0] == "172", let second = Int(parts[1]), (16...31).contains(second) {
            return true
        }
        return false
    }
}
