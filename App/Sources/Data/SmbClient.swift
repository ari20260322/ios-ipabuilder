import Foundation
import Darwin

struct SmbTransportOptions: Equatable {
    let label: String
    let connectTimeoutSeconds: Int
    let sendTimeoutSeconds: Int
    let receiveTimeoutSeconds: Int
    let maxDialect: UInt16
    let preferSigning: Bool
    let queryDirectoryOutputBufferLength: UInt32
    let maxTransactSize: UInt32
    let socketRecvBufferSize: Int32
    let socketSendBufferSize: Int32
    let writeChunkSizeCap: Int

    /// 4G+VPN・大容量フォルダ対応の標準設定（タイムアウト 15/30/35秒、バッファ明示）
    static let standard = SmbTransportOptions(
        label: "標準モード",
        connectTimeoutSeconds: 15,
        sendTimeoutSeconds: 30,
        receiveTimeoutSeconds: 35,
        maxDialect: 0x0311,
        preferSigning: true,
        queryDirectoryOutputBufferLength: 16384,
        maxTransactSize: 32768,
        socketRecvBufferSize: 65535,
        socketSendBufferSize: 65535,
        writeChunkSizeCap: 65536
    )

    /// 通信・応答読み取りエラー時の互換モード（SMB 2.0.2 / 任意署名なし / 小バッファ / タイムアウト 20/45/50秒）
    /// ※単一コマンド送受信のためバッチング(compounding)は常に無効。
    static let compatibility = SmbTransportOptions(
        label: "互換モード(SMB2.0.2)",
        connectTimeoutSeconds: 20,
        sendTimeoutSeconds: 45,
        receiveTimeoutSeconds: 50,
        maxDialect: 0x0202,
        preferSigning: false,
        queryDirectoryOutputBufferLength: 8192,
        maxTransactSize: 16384,
        socketRecvBufferSize: 65535,
        socketSendBufferSize: 65535,
        writeChunkSizeCap: 32768
    )
}

enum SmbError: LocalizedError {
    case invalidHost
    case connectionFailed(String, cause: String? = nil)
    case timeout(String = "タイムアウト", cause: String? = nil)
    case disconnected(String = "サーバーとの接続が切断されました。", cause: String? = nil)
    case smb1Unsupported
    case protocolError(String, cause: String? = nil)
    case ntStatus(UInt32, String)
    case authFailed
    case noShareSelected
    case invalidFolderName
    case localFileError(String)
    case encryptionRequired

    var errorDescription: String? {
        switch self {
        case .invalidHost:
            return "ホスト / IPアドレスが不正です。"
        case .connectionFailed(let detail, _):
            return "サーバーに接続できません（\(detail)）。"
        case .timeout(let detail, _):
            return "サーバーに接続できません（\(detail)）。"
        case .disconnected(let detail, _):
            return detail.isEmpty ? "サーバーとの接続が切断されました。" : detail
        case .smb1Unsupported:
            return "SMB1のみのサーバーには未対応です（SMB2 / SMB3対応サーバーをご利用ください）。"
        case .protocolError(let detail, _):
            return "通信エラー: \(detail)"
        case .authFailed:
            return "認証に失敗しました。ユーザー名・パスワードを確認してください。"
        case .noShareSelected:
            return "アップロード先の共有フォルダを選択してください。"
        case .invalidFolderName:
            return "使用できないフォルダ名です。"
        case .localFileError(let detail):
            return "ファイルを読み込めませんでした: \(detail)"
        case .encryptionRequired:
            return "サーバーがSMB3暗号化を必須にしています。現在のクライアントは暗号化必須共有に未対応です。"
        case .ntStatus(let code, let context):
            let msg = SmbError.describeStatus(code)
            return context.isEmpty ? msg : "\(context): \(msg)"
        }
    }

    var caseName: String {
        switch self {
        case .invalidHost: return "SmbError.invalidHost"
        case .connectionFailed: return "SmbError.connectionFailed"
        case .timeout: return "SmbError.timeout"
        case .disconnected: return "SmbError.disconnected"
        case .smb1Unsupported: return "SmbError.smb1Unsupported"
        case .protocolError: return "SmbError.protocolError"
        case .ntStatus(let code, _): return String(format: "SmbError.ntStatus(0x%08X)", code)
        case .authFailed: return "SmbError.authFailed"
        case .noShareSelected: return "SmbError.noShareSelected"
        case .invalidFolderName: return "SmbError.invalidFolderName"
        case .localFileError: return "SmbError.localFileError"
        case .encryptionRequired: return "SmbError.encryptionRequired"
        }
    }

    var causeDescription: String? {
        switch self {
        case .connectionFailed(_, let cause),
             .timeout(_, let cause),
             .disconnected(_, let cause),
             .protocolError(_, let cause):
            return cause
        default:
            return nil
        }
    }

    var failureReason: String? {
        causeDescription
    }

    /// 互換モード(SMB2.0.2)での1回リトライ対象（通信・応答読み取り系エラーのみ）
    var isRetryableTransportError: Bool {
        switch self {
        case .timeout, .disconnected, .protocolError:
            return true
        case .invalidHost, .connectionFailed, .smb1Unsupported, .ntStatus,
             .authFailed, .noShareSelected, .invalidFolderName,
             .localFileError, .encryptionRequired:
            return false
        }
    }

    func withCommandContext(
        command: String,
        messageId: UInt64,
        status: UInt32? = nil,
        flags: UInt32? = nil
    ) -> SmbError {
        var meta = "command=\(command),mid=\(messageId)"
        if let status = status {
            meta += String(format: ",status=0x%08X", status)
        }
        if let flags = flags {
            meta += String(format: ",flags=0x%04X", flags)
        }
        func mergeCause(_ existing: String?) -> String {
            if let existing = existing, !existing.isEmpty {
                if existing.contains("command=") { return existing }
                return "\(meta) / \(existing)"
            }
            return meta
        }
        switch self {
        case .timeout(let detail, let cause):
            return .timeout(detail, cause: mergeCause(cause))
        case .disconnected(let detail, let cause):
            return .disconnected(detail, cause: mergeCause(cause))
        case .protocolError(let detail, let cause):
            return .protocolError(detail, cause: mergeCause(cause))
        case .connectionFailed(let detail, let cause):
            return .connectionFailed(detail, cause: mergeCause(cause))
        default:
            return self
        }
    }

    func withCompatRetryNote(initialError: SmbError) -> SmbError {
        let initialSummary: String
        if let initCause = initialError.causeDescription, !initCause.isEmpty {
            initialSummary = "\(initialError.caseName): \(initCause)"
        } else {
            initialSummary = "\(initialError.caseName): \(initialError.errorDescription ?? "")"
        }
        let suffix = " [互換モード再試行後も失敗 / 初回: \(initialSummary)]"
        switch self {
        case .timeout(let detail, let cause):
            return .timeout(detail, cause: (cause ?? "") + suffix)
        case .disconnected(let detail, let cause):
            return .disconnected(detail, cause: (cause ?? "") + suffix)
        case .protocolError(let detail, let cause):
            return .protocolError(detail, cause: (cause ?? "") + suffix)
        case .connectionFailed(let detail, let cause):
            return .connectionFailed(detail, cause: (cause ?? "") + suffix)
        default:
            return self
        }
    }

    static func formatErrorWithCause(_ error: Error) -> String {
        if let smbError = error as? SmbError {
            let base = smbError.errorDescription ?? String(describing: smbError)
            if let cause = smbError.causeDescription, !cause.isEmpty {
                return "\(base)\n(原因: \(smbError.caseName): \(cause))"
            }
            return base
        }
        let nsErr = error as NSError
        let typeName = String(describing: type(of: error))
        var causeText = "\(typeName) [\(nsErr.domain):\(nsErr.code)]"
        if let underlying = nsErr.userInfo[NSUnderlyingErrorKey] as? NSError {
            causeText += " / underlying=\(underlying.domain):\(underlying.code) \(underlying.localizedDescription)"
        }
        return "\(error.localizedDescription)\n(原因: \(causeText))"
    }

    static func describeStatus(_ code: UInt32) -> String {
        switch code {
        case 0xC000006D, 0xC000006E, 0xC000006F, 0xC0000072:
            return "認証に失敗しました（0x\(String(code, radix: 16).uppercased())）"
        case 0xC0000022:
            return "アクセスが拒否されました（権限不足）"
        case 0xC00000CC:
            return "共有フォルダが見つかりません"
        case 0xC0000034, 0xC000003A:
            return "指定されたファイルまたはフォルダが見つかりません"
        case 0xC0000035:
            return "同名のファイルまたはフォルダが既に存在します"
        case 0xC0000043:
            return "ファイルが他のプロセスで使用中です"
        case 0xC000007F:
            return "サーバーの空き容量が不足しています"
        case 0xC00000A2:
            return "書き込みが禁止されています"
        case 0xC000000D:
            return "パラメータが不正です"
        default:
            return "SMBエラー (0x\(String(format: "%08X", code)))"
        }
    }
}

private struct ByteWriter {
    var bytes: [UInt8] = []

    mutating func writeU8(_ v: UInt8) { bytes.append(v) }
    mutating func writeBytes(_ b: [UInt8]) { bytes.append(contentsOf: b) }
    mutating func writeZeros(_ count: Int) { bytes.append(contentsOf: [UInt8](repeating: 0, count: count)) }

    mutating func writeU16LE(_ v: UInt16) {
        bytes.append(UInt8(v & 0xFF))
        bytes.append(UInt8((v >> 8) & 0xFF))
    }

    mutating func writeU32LE(_ v: UInt32) {
        bytes.append(UInt8(v & 0xFF))
        bytes.append(UInt8((v >> 8) & 0xFF))
        bytes.append(UInt8((v >> 16) & 0xFF))
        bytes.append(UInt8((v >> 24) & 0xFF))
    }

    mutating func writeU64LE(_ v: UInt64) {
        for s in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8((v >> s) & 0xFF))
        }
    }

    mutating func align4() {
        let rem = bytes.count % 4
        if rem != 0 {
            writeZeros(4 - rem)
        }
    }
}

private struct ByteReader {
    let bytes: [UInt8]
    var offset: Int = 0

    init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.offset = offset
    }

    var remaining: Int { max(0, bytes.count - offset) }

    mutating func readU8() -> UInt8? {
        guard offset + 1 <= bytes.count else { return nil }
        let v = bytes[offset]; offset += 1; return v
    }

    mutating func readU16LE() -> UInt16? {
        guard offset + 2 <= bytes.count else { return nil }
        let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        offset += 2
        return v
    }

    mutating func readU32LE() -> UInt32? {
        guard offset + 4 <= bytes.count else { return nil }
        let v = UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
        offset += 4
        return v
    }

    mutating func readU64LE() -> UInt64? {
        guard offset + 8 <= bytes.count else { return nil }
        var v: UInt64 = 0
        for i in 0..<8 {
            v |= UInt64(bytes[offset + i]) << (i * 8)
        }
        offset += 8
        return v
    }

    mutating func readBytes(_ count: Int) -> [UInt8]? {
        guard count >= 0, offset + count <= bytes.count else { return nil }
        let slice = Array(bytes[offset..<(offset + count)])
        offset += count
        return slice
    }

    mutating func align4() {
        let rem = offset % 4
        if rem != 0 { offset += (4 - rem) }
    }
}

private final class TcpSocket {
    private var fd: Int32 = -1
    private var sendTimeoutSeconds: Int = SmbTransportOptions.standard.sendTimeoutSeconds
    private var receiveTimeoutSeconds: Int = SmbTransportOptions.standard.receiveTimeoutSeconds

    deinit {
        closeSocket()
    }

    private static func posixMessage(_ err: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 128)
        if strerror_r(err, &buf, buf.count) == 0 {
            return String(cString: buf)
        }
        return "errno=\(err)"
    }

    func connect(host: String, port: UInt16, options: SmbTransportOptions) throws {
        self.sendTimeoutSeconds = options.sendTimeoutSeconds
        self.receiveTimeoutSeconds = options.receiveTimeoutSeconds

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP

        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = String(port)
        let rc = getaddrinfo(host, portStr, &hints, &res)
        guard rc == 0, let firstAddr = res else {
            let gaiMsg = String(cString: gai_strerror(rc))
            throw SmbError.connectionFailed("名前解決に失敗", cause: "getaddrinfo rc=\(rc): \(gaiMsg)")
        }
        defer { freeaddrinfo(res) }

        var lastError: SmbError = .connectionFailed("到達不能", cause: "no reachable address")
        var current: UnsafeMutablePointer<addrinfo>? = firstAddr

        while let ai = current {
            let sock = Darwin.socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if sock < 0 {
                let err = Darwin.errno
                lastError = .connectionFailed("ソケット作成失敗", cause: "socket errno=\(err): \(Self.posixMessage(err))")
                current = ai.pointee.ai_next
                continue
            }

            var yes: Int32 = 1
            setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))

            // VPNの小MTU・大容量一覧向けに送受信バッファサイズを明示
            if options.socketRecvBufferSize > 0 {
                var rcvBuf = options.socketRecvBufferSize
                _ = setsockopt(sock, SOL_SOCKET, SO_RCVBUF, &rcvBuf, socklen_t(MemoryLayout<Int32>.size))
            }
            if options.socketSendBufferSize > 0 {
                var sndBuf = options.socketSendBufferSize
                _ = setsockopt(sock, SOL_SOCKET, SO_SNDBUF, &sndBuf, socklen_t(MemoryLayout<Int32>.size))
            }

            // Non-blocking connect with poll timeout
            let origFlags = fcntl(sock, F_GETFL, 0)
            _ = fcntl(sock, F_SETFL, origFlags | O_NONBLOCK)

            let cRes = Darwin.connect(sock, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
            var connected = false
            if cRes == 0 {
                connected = true
            } else {
                let connectErr = Darwin.errno
                if connectErr == EINPROGRESS {
                    var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
                    let pRes = Darwin.poll(&pfd, 1, Int32(options.connectTimeoutSeconds * 1000))
                    if pRes > 0 {
                        var soErr: Int32 = 0
                        var soLen = socklen_t(MemoryLayout<Int32>.size)
                        getsockopt(sock, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
                        if soErr == 0 {
                            connected = true
                        } else {
                            lastError = .connectionFailed(
                                Self.posixMessage(soErr),
                                cause: "connect SO_ERROR errno=\(soErr): \(Self.posixMessage(soErr))"
                            )
                        }
                    } else if pRes == 0 {
                        lastError = .timeout(
                            "接続タイムアウト（\(options.connectTimeoutSeconds)秒）",
                            cause: "poll connect timeout (\(options.connectTimeoutSeconds)s)"
                        )
                    } else {
                        let pollErr = Darwin.errno
                        lastError = .connectionFailed(
                            Self.posixMessage(pollErr),
                            cause: "poll errno=\(pollErr): \(Self.posixMessage(pollErr))"
                        )
                    }
                } else {
                    lastError = .connectionFailed(
                        Self.posixMessage(connectErr),
                        cause: "connect errno=\(connectErr): \(Self.posixMessage(connectErr))"
                    )
                }
            }

            if connected {
                _ = fcntl(sock, F_SETFL, origFlags & ~O_NONBLOCK)
                var rcvTv = timeval(tv_sec: options.receiveTimeoutSeconds, tv_usec: 0)
                var sndTv = timeval(tv_sec: options.sendTimeoutSeconds, tv_usec: 0)
                setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &rcvTv, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &sndTv, socklen_t(MemoryLayout<timeval>.size))
                self.fd = sock
                return
            } else {
                Darwin.close(sock)
            }
            current = ai.pointee.ai_next
        }

        throw lastError
    }

    func sendAll(_ data: [UInt8]) throws {
        guard fd >= 0 else {
            throw SmbError.disconnected("サーバーとの接続が切断されました。", cause: "socket fd closed before send")
        }
        var sent = 0
        while sent < data.count {
            let n = data.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
            }
            if n < 0 {
                let err = Darwin.errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK || err == ETIMEDOUT {
                    throw SmbError.timeout(
                        "送信タイムアウト（\(sendTimeoutSeconds)秒）",
                        cause: "send errno=\(err): \(Self.posixMessage(err)) (sent=\(sent)/\(data.count))"
                    )
                }
                throw SmbError.disconnected(
                    "送信中に接続が切断されました。",
                    cause: "send errno=\(err): \(Self.posixMessage(err)) (sent=\(sent)/\(data.count))"
                )
            }
            if n == 0 {
                throw SmbError.disconnected(
                    "送信中に相手から切断されました。",
                    cause: "EOF on send (n=0, sent=\(sent)/\(data.count))"
                )
            }
            sent += n
        }
    }

    func recvExact(_ count: Int) throws -> [UInt8] {
        guard fd >= 0 else {
            throw SmbError.disconnected("サーバーとの接続が切断されました。", cause: "socket fd closed before recv")
        }
        if count == 0 { return [] }
        var buf = [UInt8](repeating: 0, count: count)
        var received = 0
        while received < count {
            let n = buf.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.recv(fd, base.advanced(by: received), count - received, 0)
            }
            if n < 0 {
                let err = Darwin.errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK || err == ETIMEDOUT {
                    throw SmbError.timeout(
                        "受信タイムアウト（\(receiveTimeoutSeconds)秒）",
                        cause: "recv errno=\(err): \(Self.posixMessage(err)) (received=\(received)/\(count))"
                    )
                }
                throw SmbError.disconnected(
                    "受信中に接続が切断されました。",
                    cause: "recv errno=\(err): \(Self.posixMessage(err)) (received=\(received)/\(count))"
                )
            }
            if n == 0 {
                throw SmbError.disconnected(
                    "受信中に相手から切断されました。",
                    cause: "EOF on recv (n=0, received=\(received)/\(count))"
                )
            }
            received += n
        }
        return buf
    }

    func closeSocket() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }
}

final class SmbClient {
    private static let smb2Magic: [UInt8] = [0xFE, 0x53, 0x4D, 0x42]
    private static let smb1Magic: [UInt8] = [0xFF, 0x53, 0x4D, 0x42]

    private static let cmdNegotiate: UInt16 = 0x0000
    private static let cmdSessionSetup: UInt16 = 0x0001
    private static let cmdLogoff: UInt16 = 0x0002
    private static let cmdTreeConnect: UInt16 = 0x0003
    private static let cmdTreeDisconnect: UInt16 = 0x0004
    private static let cmdCreate: UInt16 = 0x0005
    private static let cmdClose: UInt16 = 0x0006
    private static let cmdRead: UInt16 = 0x0008
    private static let cmdWrite: UInt16 = 0x0009
    private static let cmdIoctl: UInt16 = 0x000B
    private static let cmdQueryDirectory: UInt16 = 0x000E

    private static let statusSuccess: UInt32 = 0x00000000
    private static let statusPending: UInt32 = 0x00000103
    private static let statusMoreProcessing: UInt32 = 0xC0000016
    private static let statusNoMoreFiles: UInt32 = 0x80000006
    private static let statusBufferOverflow: UInt32 = 0x80000005
    private static let statusObjectNameCollision: UInt32 = 0xC0000035
    private static let statusObjectNameNotFound: UInt32 = 0xC0000034
    private static let statusObjectPathNotFound: UInt32 = 0xC000003A
    private static let statusLogonFailure: UInt32 = 0xC000006D

    private static let flagSigned: UInt32 = 0x00000008
    private static let secModeSigningRequired: UInt16 = 0x0002
    private static let sessionFlagIsGuest: UInt16 = 0x0001
    private static let sessionFlagIsNull: UInt16 = 0x0002
    private static let sessionFlagEncryptData: UInt16 = 0x0004

    private static let fileAttrHidden: UInt32 = 0x00000002
    private static let fileAttrSystem: UInt32 = 0x00000004
    private static let fileAttrDirectory: UInt32 = 0x00000010

    private let options: SmbTransportOptions
    private let socket = TcpSocket()
    private var messageId: UInt64 = 0
    private var sessionId: UInt64 = 0
    private var treeId: UInt32 = 0
    private var dialect: UInt16 = 0
    private var signingRequired: Bool = false
    private var signingEnabled: Bool = false
    private var signingKey: [UInt8] = []
    private var preauthHash: [UInt8] = [UInt8](repeating: 0, count: 64)
    private var maxTransactSize: UInt32
    private var maxWriteSize: UInt32 = 65536
    private var maxReadSize: UInt32 = 65536
    private var clientGuid: [UInt8] = CryptoPrimitives.randomBytes(16)
    private var currentHost: String = ""
    private var loggedIn: Bool = false

    init(options: SmbTransportOptions = .standard) {
        self.options = options
        self.maxTransactSize = options.maxTransactSize
    }

    private static func commandName(_ cmd: UInt16) -> String {
        switch cmd {
        case cmdNegotiate: return "SMB2_NEGOTIATE"
        case cmdSessionSetup: return "SMB2_SESSION_SETUP"
        case cmdLogoff: return "SMB2_LOGOFF"
        case cmdTreeConnect: return "SMB2_TREE_CONNECT"
        case cmdTreeDisconnect: return "SMB2_TREE_DISCONNECT"
        case cmdCreate: return "SMB2_CREATE"
        case cmdClose: return "SMB2_CLOSE"
        case cmdRead: return "SMB2_READ"
        case cmdWrite: return "SMB2_WRITE"
        case cmdIoctl: return "SMB2_IOCTL"
        case cmdQueryDirectory: return "SMB2_QUERY_DIRECTORY"
        default: return String(format: "SMB2_0x%04X", cmd)
        }
    }

    func connectAndAuthenticate(config: SmbConnectionConfig, forceGuest: Bool) throws {
        let host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { throw SmbError.invalidHost }
        currentHost = host

        try socket.connect(host: host, port: 445, options: options)
        try negotiate()
        try sessionSetup(config: config, forceGuest: forceGuest || config.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        loggedIn = true
    }

    func disconnect() {
        if treeId != 0 {
            try? treeDisconnect()
        }
        if loggedIn && sessionId != 0 {
            let body: [UInt8] = [0x04, 0x00, 0x00, 0x00]
            _ = try? sendAndReceive(command: Self.cmdLogoff, body: body, treeId: 0)
            loggedIn = false
        }
        socket.closeSocket()
    }

    // MARK: - Framing & Header

    private struct Smb2Response {
        let rawMessage: [UInt8]
        let status: UInt32
        let flags: UInt32
        let messageId: UInt64
        let treeId: UInt32
        let sessionId: UInt64
        let body: [UInt8]
    }

    private func writeNetBIOS(_ smbMessage: [UInt8]) throws {
        let len = smbMessage.count
        var frame = [UInt8]()
        frame.reserveCapacity(4 + len)
        frame.append(0x00)
        frame.append(UInt8((len >> 16) & 0xFF))
        frame.append(UInt8((len >> 8) & 0xFF))
        frame.append(UInt8(len & 0xFF))
        frame.append(contentsOf: smbMessage)
        try socket.sendAll(frame)
    }

    private func readNetBIOS() throws -> [UInt8] {
        var keepAliveCount = 0
        while true {
            let hdr = try socket.recvExact(4)
            let msgType = hdr[0]
            let length = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            if msgType == 0x85 {
                // Keep-alive packet; ignore (with upper bound to avoid infinite loop)
                keepAliveCount += 1
                if keepAliveCount > 60 {
                    throw SmbError.timeout(
                        "応答待ちタイムアウト（Keep-Alive継続）",
                        cause: "received >60 NetBIOS keep-alive frames"
                    )
                }
                continue
            }
            guard msgType == 0x00, length >= 4, length <= 16 * 1024 * 1024 else {
                throw SmbError.protocolError(
                    "不正なNetBIOSフレーム",
                    cause: String(format: "NetBIOS msgType=0x%02X length=%d", msgType, length)
                )
            }
            return try socket.recvExact(length)
        }
    }

    private func computeSignature(for message: [UInt8]) -> [UInt8] {
        if dialect >= 0x0300 {
            return CryptoPrimitives.aes128CMAC(key: signingKey, message: message)
        } else {
            return Array(CryptoPrimitives.hmacSHA256(key: signingKey, data: message).prefix(16))
        }
    }

    private func buildHeader(
        command: UInt16,
        treeId: UInt32,
        creditCharge: UInt16 = 1,
        shouldSign: Bool
    ) -> ([UInt8], UInt64) {
        let msgId = messageId
        messageId &+= 1

        var w = ByteWriter()
        w.writeBytes(Self.smb2Magic)
        w.writeU16LE(64) // StructureSize
        w.writeU16LE(creditCharge)
        w.writeU32LE(0) // Status
        w.writeU16LE(command)
        w.writeU16LE(32) // CreditRequest
        w.writeU32LE(shouldSign ? Self.flagSigned : 0)
        w.writeU32LE(0) // NextCommand
        w.writeU64LE(msgId)
        w.writeU32LE(0) // ProcessId
        w.writeU32LE(treeId)
        w.writeU64LE(sessionId)
        w.writeZeros(16) // Signature placeholder
        return (w.bytes, msgId)
    }

    private func parseResponse(_ raw: [UInt8]) throws -> Smb2Response {
        guard raw.count >= 64 else {
            throw SmbError.protocolError(
                "SMB2応答が短すぎます",
                cause: "rawLength=\(raw.count) (<64)"
            )
        }
        let magic = Array(raw[0..<4])
        if magic == Self.smb1Magic {
            throw SmbError.smb1Unsupported
        }
        guard magic == Self.smb2Magic else {
            let magicHex = magic.map { String(format: "%02X", $0) }.joined()
            throw SmbError.protocolError(
                "非対応プロトコル応答",
                cause: "magic=0x\(magicHex) rawLength=\(raw.count)"
            )
        }
        var r = ByteReader(raw, offset: 8)
        let status = r.readU32LE() ?? 0
        _ = r.readU16LE() // command
        _ = r.readU16LE() // credits
        let flags = r.readU32LE() ?? 0
        _ = r.readU32LE() // nextCommand
        let msgId = r.readU64LE() ?? 0
        _ = r.readU32LE() // processId
        let tId = r.readU32LE() ?? 0
        let sId = r.readU64LE() ?? 0
        let body = Array(raw[64...])
        return Smb2Response(rawMessage: raw, status: status, flags: flags, messageId: msgId, treeId: tId, sessionId: sId, body: body)
    }

    private func sendAndReceive(
        command: UInt16,
        body: [UInt8],
        treeId: UInt32,
        creditCharge: UInt16 = 1,
        allowSigning: Bool = true
    ) throws -> (request: [UInt8], response: Smb2Response) {
        let shouldSign = allowSigning && signingEnabled && !signingKey.isEmpty
        var (header, msgId) = buildHeader(command: command, treeId: treeId, creditCharge: creditCharge, shouldSign: shouldSign)
        let cmdLabel = Self.commandName(command)
        header.append(contentsOf: body)
        if shouldSign {
            let sig = computeSignature(for: header)
            for i in 0..<16 {
                header[48 + i] = sig[i]
            }
        }
        var lastStatus: UInt32? = nil
        var lastFlags: UInt32? = nil
        do {
            try writeNetBIOS(header)

            var pendingCount = 0
            while true {
                let rawResp = try readNetBIOS()
                let parsed = try parseResponse(rawResp)
                lastStatus = parsed.status
                lastFlags = parsed.flags
                if parsed.status == Self.statusPending {
                    // Async interim response; wait for final response
                    pendingCount += 1
                    if pendingCount > 60 {
                        throw SmbError.timeout(
                            "応答待ちタイムアウト（STATUS_PENDING継続）",
                            cause: "exceeded 60 STATUS_PENDING interim responses"
                        )
                    }
                    continue
                }
                return (header, parsed)
            }
        } catch let smbErr as SmbError {
            throw smbErr.withCommandContext(
                command: cmdLabel,
                messageId: msgId,
                status: lastStatus,
                flags: lastFlags
            )
        }
    }

    // MARK: - Negotiate & Session Setup

    private func negotiate() throws {
        let allDialects: [UInt16] = [0x0202, 0x0210, 0x0300, 0x0302, 0x0311]
        let filteredDialects = allDialects.filter { $0 <= options.maxDialect }
        let dialects = filteredDialects.isEmpty ? [0x0202] : filteredDialects
        let includePreauth = dialects.contains(0x0311)

        var w = ByteWriter()
        w.writeU16LE(36) // StructureSize
        w.writeU16LE(UInt16(dialects.count))
        w.writeU16LE(0x0001) // SecurityMode: SIGNING_ENABLED
        w.writeU16LE(0) // Reserved
        w.writeU32LE(0x00000000) // Capabilities (no encryption advertised)
        w.writeBytes(clientGuid)

        if includePreauth {
            // NegotiateContextOffset: 64(hdr) + 36(body) + 10(dialects) + 2(pad) = 112 (8-byte aligned)
            w.writeU32LE(112)
            w.writeU16LE(1) // NegotiateContextCount = 1 (Preauth Integrity)
            w.writeU16LE(0) // Reserved2
            for d in dialects {
                w.writeU16LE(d)
            }
            w.writeZeros(2) // Pad to 112 bytes

            // SMB2_PREAUTH_INTEGRITY_CAPABILITIES (0x0001)
            w.writeU16LE(0x0001) // ContextType
            w.writeU16LE(38)     // DataLength (2 + 2 + 2 + 32)
            w.writeU32LE(0)      // Reserved
            w.writeU16LE(1)      // HashAlgorithmCount
            w.writeU16LE(32)     // SaltLength
            w.writeU16LE(0x0001) // SHA-512
            w.writeBytes(CryptoPrimitives.randomBytes(32))
        } else {
            // SMB 2.0.2〜3.0.2 ではこの8バイトは ClientStartTime (0)
            w.writeU64LE(0)
            for d in dialects {
                w.writeU16LE(d)
            }
        }

        let (reqBytes, resp) = try sendAndReceive(command: Self.cmdNegotiate, body: w.bytes, treeId: 0, allowSigning: false)
        guard resp.status == Self.statusSuccess else {
            throw SmbError.ntStatus(resp.status, "ネゴシエーション失敗")
        }
        guard resp.body.count >= 40 else {
            throw SmbError.protocolError(
                "NEGOTIATE応答が不正です",
                cause: String(format: "command=SMB2_NEGOTIATE,mid=%llu,status=0x%08X,flags=0x%04X / bodyLength=%d (<40)", resp.messageId, resp.status, resp.flags, resp.body.count)
            )
        }

        var r = ByteReader(resp.body, offset: 2)
        let secMode = r.readU16LE() ?? 0
        dialect = r.readU16LE() ?? 0x0202
        _ = r.readU16LE() // NegotiateContextCount
        _ = r.readBytes(16) // ServerGuid
        _ = r.readU32LE() // Capabilities
        let serverMaxTransact = max(4096, r.readU32LE() ?? 65536)
        maxTransactSize = min(serverMaxTransact, options.maxTransactSize)
        maxReadSize = max(4096, r.readU32LE() ?? 65536)
        maxWriteSize = max(4096, r.readU32LE() ?? 65536)

        signingRequired = (secMode & Self.secModeSigningRequired) != 0

        if dialect == 0x0311 {
            preauthHash = CryptoPrimitives.sha512(preauthHash + reqBytes)
            preauthHash = CryptoPrimitives.sha512(preauthHash + resp.rawMessage)
        }
    }

    private func buildSessionSetupBody(securityBlob: [UInt8]) -> [UInt8] {
        var w = ByteWriter()
        w.writeU16LE(25) // StructureSize
        w.writeU8(0)     // Flags
        w.writeU8(0x01)  // SecurityMode: SIGNING_ENABLED
        w.writeU32LE(0)  // Capabilities
        w.writeU32LE(0)  // Channel
        w.writeU16LE(88) // SecurityBufferOffset (64 + 24)
        w.writeU16LE(UInt16(securityBlob.count))
        w.writeU64LE(0)  // PreviousSessionId
        w.writeBytes(securityBlob)
        return w.bytes
    }

    private func parseSessionSetupBlob(_ body: [UInt8]) -> (sessionFlags: UInt16, securityBlob: [UInt8]) {
        guard body.count >= 8 else { return (0, []) }
        var r = ByteReader(body, offset: 2)
        let sessionFlags = r.readU16LE() ?? 0
        let secOff = Int(r.readU16LE() ?? 0)
        let secLen = Int(r.readU16LE() ?? 0)
        let relStart = secOff - 64
        if secLen > 0 && relStart >= 0 && relStart + secLen <= body.count {
            return (sessionFlags, Array(body[relStart..<(relStart + secLen)]))
        }
        return (sessionFlags, [])
    }

    private func sessionSetup(config: SmbConnectionConfig, forceGuest: Bool) throws {
        let type1 = NtlmAuth.buildNegotiateType1()
        let spnego1 = NtlmAuth.wrapSPNEGOInit(ntlmType1: type1)
        let (req1, resp1) = try sendAndReceive(
            command: Self.cmdSessionSetup,
            body: buildSessionSetupBody(securityBlob: spnego1),
            treeId: 0,
            allowSigning: false
        )

        guard resp1.status == Self.statusMoreProcessing else {
            if resp1.status == Self.statusLogonFailure {
                throw SmbError.authFailed
            }
            throw SmbError.ntStatus(resp1.status, "セッション開始失敗")
        }

        sessionId = resp1.sessionId
        if dialect == 0x0311 {
            preauthHash = CryptoPrimitives.sha512(preauthHash + req1)
            preauthHash = CryptoPrimitives.sha512(preauthHash + resp1.rawMessage)
        }

        let (_, challengeBlob) = parseSessionSetupBlob(resp1.body)
        guard let type2 = NtlmAuth.extractNTLMMessage(from: challengeBlob) else {
            throw SmbError.protocolError("サーバーのNTLMチャレンジを解析できませんでした")
        }

        let (type3, exportedKey) = try NtlmAuth.buildAuthenticateType3(
            type1: type1,
            type2: type2,
            username: forceGuest ? "" : config.username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: forceGuest ? "" : config.password,
            domain: forceGuest ? "" : config.domain.trimmingCharacters(in: .whitespacesAndNewlines),
            anonymous: forceGuest
        )
        let spnego3 = NtlmAuth.wrapSPNEGOResponse(ntlmType3: type3)
        let (req2, resp2) = try sendAndReceive(
            command: Self.cmdSessionSetup,
            body: buildSessionSetupBody(securityBlob: spnego3),
            treeId: 0,
            allowSigning: false
        )

        if dialect == 0x0311 {
            preauthHash = CryptoPrimitives.sha512(preauthHash + req2)
        }

        if resp2.status == Self.statusLogonFailure {
            throw SmbError.authFailed
        }
        guard resp2.status == Self.statusSuccess else {
            throw SmbError.ntStatus(resp2.status, "ログイン失敗")
        }

        sessionId = resp2.sessionId
        let (sessionFlags, _) = parseSessionSetupBlob(resp2.body)
        if (sessionFlags & Self.sessionFlagEncryptData) != 0 {
            throw SmbError.encryptionRequired
        }

        let isGuestOrNull = forceGuest
            || (sessionFlags & Self.sessionFlagIsGuest) != 0
            || (sessionFlags & Self.sessionFlagIsNull) != 0

        if !isGuestOrNull && (signingRequired || (options.preferSigning && dialect == 0x0311)) {
            var key16 = Array(exportedKey.prefix(16))
            if key16.count < 16 {
                key16.append(contentsOf: [UInt8](repeating: 0, count: 16 - key16.count))
            }
            if dialect == 0x0311 {
                signingKey = CryptoPrimitives.smb3KDF(
                    sessionKey16: key16,
                    label: Array("SMBSigningKey\0".utf8),
                    context: preauthHash
                )
            } else if dialect >= 0x0300 {
                signingKey = CryptoPrimitives.smb3KDF(
                    sessionKey16: key16,
                    label: Array("SMB2AESCMAC\0".utf8),
                    context: Array("SmbSign\0".utf8)
                )
            } else {
                signingKey = key16
            }
            signingEnabled = true
        }
    }

    // MARK: - Tree Connect / Disconnect

    func treeConnect(share: String) throws {
        if treeId != 0 {
            try? treeDisconnect()
        }
        let cleanShare = share.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "\\", with: "")
        let uncPath = "\\\\\(currentHost)\\\(cleanShare)"
        let pathBytes = CryptoPrimitives.utf16LE(uncPath)

        var w = ByteWriter()
        w.writeU16LE(9) // StructureSize
        w.writeU16LE(0) // Flags / Reserved
        w.writeU16LE(72) // PathOffset (64 + 8)
        w.writeU16LE(UInt16(pathBytes.count))
        w.writeBytes(pathBytes)

        let (_, resp) = try sendAndReceive(command: Self.cmdTreeConnect, body: w.bytes, treeId: 0)
        guard resp.status == Self.statusSuccess else {
            throw SmbError.ntStatus(resp.status, "共有フォルダ接続失敗 (\(cleanShare))")
        }
        treeId = resp.treeId
    }

    func treeDisconnect() throws {
        guard treeId != 0 else { return }
        let tId = treeId
        treeId = 0
        let body: [UInt8] = [0x04, 0x00, 0x00, 0x00]
        _ = try sendAndReceive(command: Self.cmdTreeDisconnect, body: body, treeId: tId)
    }

    // MARK: - Create / Close

    private func smbCreate(
        path: String,
        desiredAccess: UInt32,
        fileAttributes: UInt32,
        shareAccess: UInt32 = 0x07,
        createDisposition: UInt32,
        createOptions: UInt32
    ) throws -> (status: UInt32, fileId: [UInt8]) {
        let winPath = path
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "\\")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\\"))
        let nameBytes = CryptoPrimitives.utf16LE(winPath)

        var w = ByteWriter()
        w.writeU16LE(57) // StructureSize
        w.writeU8(0)     // SecurityFlags
        w.writeU8(0)     // RequestedOplockLevel
        w.writeU32LE(2)  // ImpersonationLevel = Impersonation
        w.writeU64LE(0)  // SmbCreateFlags
        w.writeU64LE(0)  // Reserved
        w.writeU32LE(desiredAccess)
        w.writeU32LE(fileAttributes)
        w.writeU32LE(shareAccess)
        w.writeU32LE(createDisposition)
        w.writeU32LE(createOptions)
        w.writeU16LE(120) // NameOffset (64 + 56)
        w.writeU16LE(UInt16(nameBytes.count))
        w.writeU32LE(0)   // CreateContextsOffset
        w.writeU32LE(0)   // CreateContextsLength
        if nameBytes.isEmpty {
            w.writeU8(0) // Required 1-byte buffer padding for empty path
        } else {
            w.writeBytes(nameBytes)
        }

        let (_, resp) = try sendAndReceive(command: Self.cmdCreate, body: w.bytes, treeId: treeId)
        if resp.status == Self.statusSuccess, resp.body.count >= 80 {
            let fid = Array(resp.body[64..<80])
            return (resp.status, fid)
        }
        return (resp.status, [])
    }

    private func smbClose(fileId: [UInt8]) throws {
        guard fileId.count == 16 else { return }
        var w = ByteWriter()
        w.writeU16LE(24) // StructureSize
        w.writeU16LE(0)  // Flags
        w.writeU32LE(0)  // Reserved
        w.writeBytes(fileId)
        _ = try sendAndReceive(command: Self.cmdClose, body: w.bytes, treeId: treeId)
    }

    // MARK: - List Shares (DCE/RPC srvsvc NetShareEnumAll over IPC$)

    func listShares() throws -> [SmbEntry] {
        try treeConnect(share: "IPC$")
        defer { try? treeDisconnect() }

        let (st, pipeId) = try smbCreate(
            path: "srvsvc",
            desiredAccess: 0x00100083, // READ_DATA | WRITE_DATA | READ_ATTRIBUTES | SYNCHRONIZE
            fileAttributes: 0,
            shareAccess: 0x07,
            createDisposition: 1, // FILE_OPEN
            createOptions: 0x00000040 // FILE_NON_DIRECTORY_FILE
        )
        guard st == Self.statusSuccess, pipeId.count == 16 else {
            throw SmbError.ntStatus(st, "共有フォルダ一覧の取得失敗")
        }
        defer { try? smbClose(fileId: pipeId) }

        // DCE/RPC Bind (srvsvc v3.0, NDR v2.0)
        let srvsvcUUID: [UInt8] = [0xC8, 0x4F, 0x32, 0x4B, 0x70, 0x16, 0xD3, 0x01, 0x12, 0x78, 0x5A, 0x47, 0xBF, 0x6E, 0xE1, 0x88]
        let ndrUUID: [UInt8] = [0x04, 0x5D, 0x88, 0x8A, 0xEB, 0x1C, 0xC9, 0x11, 0x9F, 0xE8, 0x08, 0x00, 0x2B, 0x10, 0x48, 0x60]

        var bind = ByteWriter()
        bind.writeBytes([5, 0, 11, 0x03]) // Ver 5.0, Bind (11), FIRST|LAST
        bind.writeU32LE(0x00000010)       // DataRep LE ASCII/IEEE
        bind.writeU16LE(72)               // FragLen
        bind.writeU16LE(0)                // AuthLen
        bind.writeU32LE(1)                // CallId
        bind.writeU16LE(4280)             // MaxXmitFrag
        bind.writeU16LE(4280)             // MaxRecvFrag
        bind.writeU32LE(0)                // AssocGroup
        bind.writeU8(1)                   // NumCtxItems
        bind.writeZeros(3)
        bind.writeU16LE(0)                // ContextId
        bind.writeU8(1)                   // NumTransItems
        bind.writeU8(0)
        bind.writeBytes(srvsvcUUID)
        bind.writeU16LE(3); bind.writeU16LE(0) // Ver 3.0
        bind.writeBytes(ndrUUID)
        bind.writeU16LE(2); bind.writeU16LE(0) // Ver 2.0

        let (bindStatus, bindAck) = try pipeTransceive(fileId: pipeId, input: bind.bytes)
        guard bindStatus == Self.statusSuccess, bindAck.count >= 16, bindAck[2] == 12 else {
            throw SmbError.protocolError("SRVSVCバインドに失敗しました")
        }

        // NetShareEnumAll (Opnum 15, Level 1)
        var stub = ByteWriter()
        let serverUnc = "\\\\\(currentHost)\0"
        let uncBytes = CryptoPrimitives.utf16LE(serverUnc)
        let charCount = UInt32(serverUnc.utf16.count)
        stub.writeU32LE(0x00020000) // ServerUnc referentId
        stub.writeU32LE(charCount)  // max_count
        stub.writeU32LE(0)          // offset
        stub.writeU32LE(charCount)  // actual_count
        stub.writeBytes(uncBytes)
        stub.align4()
        stub.writeU32LE(1)          // Level = 1
        stub.writeU32LE(1)          // InfoStruct.Level = 1
        stub.writeU32LE(1)          // Union switch = 1
        stub.writeU32LE(0x00020004) // Container referentId
        stub.writeU32LE(0)          // EntriesRead = 0
        stub.writeU32LE(0)          // BufferPtr = NULL
        stub.writeU32LE(0xFFFFFFFF) // PreferMaximumLength
        stub.writeU32LE(0x00020008) // ResumeHandle referentId
        stub.writeU32LE(0)          // ResumeHandle = 0

        let fragLen = 24 + stub.bytes.count
        var req = ByteWriter()
        req.writeBytes([5, 0, 0, 0x03]) // Ver 5.0, Request (0), FIRST|LAST
        req.writeU32LE(0x00000010)
        req.writeU16LE(UInt16(fragLen))
        req.writeU16LE(0) // AuthLen
        req.writeU32LE(2) // CallId
        req.writeU32LE(UInt32(stub.bytes.count)) // AllocHint
        req.writeU16LE(0) // ContextId
        req.writeU16LE(15) // Opnum = NetShareEnumAll
        req.writeBytes(stub.bytes)

        let (enumStatus, firstFrag) = try pipeTransceive(fileId: pipeId, input: req.bytes)
        guard enumStatus == Self.statusSuccess || enumStatus == Self.statusBufferOverflow else {
            throw SmbError.ntStatus(enumStatus, "共有フォルダ列挙失敗")
        }

        // Assemble single or multi-fragment DCE/RPC stub
        var fullStub: [UInt8] = []
        var chunk = firstFrag
        var loops = 0
        while loops < 64 {
            loops += 1
            guard chunk.count >= 24 else { break }
            let pType = chunk[2]
            if pType == 3 {
                // Fault PDU
                throw SmbError.protocolError("SRVSVC Fault応答")
            }
            let pFlags = chunk[3]
            let fLen = Int(UInt16(chunk[8]) | (UInt16(chunk[9]) << 8))
            let endIdx = min(chunk.count, max(24, fLen))
            if endIdx > 24 {
                fullStub.append(contentsOf: chunk[24..<endIdx])
            }
            if (pFlags & 0x02) != 0 {
                // LAST_FRAG received
                break
            }
            chunk = try pipeRead(fileId: pipeId, length: maxTransactSize)
        }

        return parseShareEnumAllStub(fullStub)
    }

    private func pipeTransceive(fileId: [UInt8], input: [UInt8]) throws -> (status: UInt32, output: [UInt8]) {
        var w = ByteWriter()
        w.writeU16LE(57) // StructureSize
        w.writeU16LE(0)  // Reserved
        w.writeU32LE(0x0011C017) // FSCTL_PIPE_TRANSCEIVE
        w.writeBytes(fileId)
        w.writeU32LE(120) // InputOffset (64 + 56)
        w.writeU32LE(UInt32(input.count))
        w.writeU32LE(0)   // MaxInputResponse
        w.writeU32LE(0)   // OutputOffset (0 when OutputCount == 0)
        w.writeU32LE(0)   // OutputCount
        w.writeU32LE(maxTransactSize) // MaxOutputResponse
        w.writeU32LE(0x00000001) // SMB2_0_IOCTL_IS_FSCTL
        w.writeU32LE(0)   // Reserved2
        w.writeBytes(input)

        let (_, resp) = try sendAndReceive(command: Self.cmdIoctl, body: w.bytes, treeId: treeId)
        if resp.body.count >= 40 {
            var r = ByteReader(resp.body, offset: 32)
            let outOff = Int(r.readU32LE() ?? 0)
            let outLen = Int(r.readU32LE() ?? 0)
            let relStart = outOff - 64
            if outLen > 0 && relStart >= 0 && relStart + outLen <= resp.body.count {
                return (resp.status, Array(resp.body[relStart..<(relStart + outLen)]))
            }
        }
        return (resp.status, [])
    }

    private func pipeRead(fileId: [UInt8], length: UInt32) throws -> [UInt8] {
        var w = ByteWriter()
        w.writeU16LE(49) // StructureSize
        w.writeU8(0x50)  // Padding
        w.writeU8(0)     // Flags
        w.writeU32LE(length)
        w.writeU64LE(0)  // Offset
        w.writeBytes(fileId)
        w.writeU32LE(0)  // MinimumCount
        w.writeU32LE(0)  // Channel
        w.writeU32LE(0)  // RemainingBytes
        w.writeU16LE(0)  // ReadChannelInfoOffset
        w.writeU16LE(0)  // ReadChannelInfoLength
        w.writeU8(0)     // Required 1-byte buffer

        let (_, resp) = try sendAndReceive(command: Self.cmdRead, body: w.bytes, treeId: treeId)
        if (resp.status == Self.statusSuccess || resp.status == Self.statusBufferOverflow), resp.body.count >= 8 {
            let dataOff = Int(resp.body[2])
            var r = ByteReader(resp.body, offset: 4)
            let dataLen = Int(r.readU32LE() ?? 0)
            let relStart = dataOff - 64
            if dataLen > 0 && relStart >= 0 && relStart + dataLen <= resp.body.count {
                return Array(resp.body[relStart..<(relStart + dataLen)])
            }
        }
        return []
    }

    private func readNdrUtf16String(_ r: inout ByteReader) -> String? {
        r.align4()
        guard let _ = r.readU32LE(), // max_count
              let _ = r.readU32LE(), // offset
              let actualCount = r.readU32LE() else { return nil }
        let byteLen = Int(actualCount) * 2
        guard byteLen >= 0, let bytes = r.readBytes(byteLen) else { return nil }
        r.align4()
        var str = CryptoPrimitives.decodeUTF16LE(bytes)
        while str.hasSuffix("\0") {
            str.removeLast()
        }
        return str
    }

    private func parseShareEnumAllStub(_ stub: [UInt8]) -> [SmbEntry] {
        var r = ByteReader(stub)
        guard let _ = r.readU32LE(), // Level
              let _ = r.readU32LE(), // Switch
              let containerPtr = r.readU32LE(), containerPtr != 0,
              let entriesRead = r.readU32LE(),
              let bufferPtr = r.readU32LE() else { return [] }
        if entriesRead == 0 || bufferPtr == 0 { return [] }
        guard let maxCount = r.readU32LE() else { return [] }

        let count = Int(min(entriesRead, maxCount, 512))
        var rawInfos: [(namePtr: UInt32, type: UInt32, remarkPtr: UInt32)] = []
        rawInfos.reserveCapacity(count)
        for _ in 0..<count {
            guard let nPtr = r.readU32LE(),
                  let sType = r.readU32LE(),
                  let remPtr = r.readU32LE() else { break }
            rawInfos.append((nPtr, sType, remPtr))
        }

        var shares: [SmbEntry] = []
        for info in rawInfos {
            let name = info.namePtr != 0 ? (readNdrUtf16String(&r) ?? "") : ""
            if info.remarkPtr != 0 {
                _ = readNdrUtf16String(&r)
            }
            let baseType = info.type & 0x00000003
            let isSpecial = (info.type & 0x80000000) != 0
            // Keep STYPE_DISKTREE (0) non-special shares excluding hidden/$
            if baseType == 0 && !isSpecial && !name.isEmpty && !FileHelpers.isHiddenOrSystemName(name) {
                shares.append(SmbEntry(
                    name: name,
                    share: name,
                    relativePath: "",
                    isDirectory: true,
                    lastModifiedMillis: 0,
                    sizeBytes: 0,
                    parentDisplayPath: "",
                    isShareRoot: true
                ))
            }
        }
        return shares.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: - Directory Listing

    func listDirectory(share: String, relativePath: String) throws -> [SmbEntry] {
        try treeConnect(share: share)
        defer { try? treeDisconnect() }
        return try listDirectoryConnected(share: share, relativePath: relativePath)
    }

    func listDirectoryConnected(share: String, relativePath: String) throws -> [SmbEntry] {
        let cleanRel = FileHelpers.normalizePath(relativePath)
        let (st, dirId) = try smbCreate(
            path: cleanRel,
            desiredAccess: 0x00100081, // FILE_LIST_DIRECTORY | FILE_READ_ATTRIBUTES | SYNCHRONIZE
            fileAttributes: 0,
            shareAccess: 0x07,
            createDisposition: 1, // FILE_OPEN
            createOptions: 0x00000001 // FILE_DIRECTORY_FILE
        )
        guard st == Self.statusSuccess, dirId.count == 16 else {
            throw SmbError.ntStatus(st, "フォルダ一覧取得失敗")
        }
        defer { try? smbClose(fileId: dirId) }

        var results: [SmbEntry] = []
        var first = true
        let pattern = CryptoPrimitives.utf16LE("*")

        let outputBufferLength = min(options.queryDirectoryOutputBufferLength, maxTransactSize)

        while true {
            if Task.isCancelled {
                throw CancellationError()
            }
            var w = ByteWriter()
            w.writeU16LE(33) // StructureSize
            w.writeU8(0x25)  // FileIdBothDirectoryInformation
            w.writeU8(first ? 0x01 : 0x00) // SMB2_RESTART_SCANS
            w.writeU32LE(0)  // FileIndex
            w.writeBytes(dirId)
            w.writeU16LE(96) // FileNameOffset (64 + 32)
            w.writeU16LE(UInt16(pattern.count))
            w.writeU32LE(outputBufferLength) // OutputBufferLength (VPN小MTU向けに16KB/8KB制限)
            w.writeBytes(pattern)
            first = false

            let (_, resp) = try sendAndReceive(command: Self.cmdQueryDirectory, body: w.bytes, treeId: treeId)
            if resp.status == Self.statusNoMoreFiles {
                break
            }
            guard resp.status == Self.statusSuccess else {
                throw SmbError.ntStatus(resp.status, "フォルダ列挙失敗")
            }
            guard resp.body.count >= 8 else {
                throw SmbError.protocolError(
                    "SMB2_QUERY_DIRECTORY応答が短すぎます",
                    cause: String(
                        format: "command=SMB2_QUERY_DIRECTORY,mid=%llu,status=0x%08X,flags=0x%04X / bodyLength=%d (<8)",
                        resp.messageId, resp.status, resp.flags, resp.body.count
                    )
                )
            }
            var r = ByteReader(resp.body, offset: 2)
            let outOff = Int(r.readU16LE() ?? 0)
            let outLen = Int(r.readU32LE() ?? 0)
            if outLen == 0 {
                break
            }
            let relStart = outOff - 64
            guard relStart >= 0, outLen <= resp.body.count - relStart else {
                throw SmbError.protocolError(
                    "SMB2_QUERY_DIRECTORY応答バッファ長が不正です",
                    cause: String(
                        format: "command=SMB2_QUERY_DIRECTORY,mid=%llu,status=0x%08X,flags=0x%04X / outOff=%d,outLen=%d,bodyLength=%d",
                        resp.messageId, resp.status, resp.flags, outOff, outLen, resp.body.count
                    )
                )
            }

            let buf = Array(resp.body[relStart..<(relStart + outLen)])
            var pos = 0
            while pos + 104 <= buf.count {
                var er = ByteReader(buf, offset: pos)
                let nextOffset = Int(er.readU32LE() ?? 0)
                er.offset = pos + 24
                let lastWriteTime = er.readU64LE() ?? 0
                er.offset = pos + 40
                let endOfFile = Int64(bitPattern: er.readU64LE() ?? 0)
                er.offset = pos + 56
                let attrs = er.readU32LE() ?? 0
                let nameLen = Int(er.readU32LE() ?? 0)

                if nameLen > 0 && pos + 104 + nameLen <= buf.count {
                    let nameBytes = Array(buf[(pos + 104)..<(pos + 104 + nameLen)])
                    let name = CryptoPrimitives.decodeUTF16LE(nameBytes)
                    let isHidden = (attrs & Self.fileAttrHidden) != 0 || (attrs & Self.fileAttrSystem) != 0
                    if !isHidden && !FileHelpers.isHiddenOrSystemName(name) {
                        let isDir = (attrs & Self.fileAttrDirectory) != 0
                        let childRel = cleanRel.isEmpty ? name : "\(cleanRel)/\(name)"
                        results.append(SmbEntry(
                            name: name,
                            share: share,
                            relativePath: childRel,
                            isDirectory: isDir,
                            lastModifiedMillis: CryptoPrimitives.fileTimeToUnixMillis(lastWriteTime),
                            sizeBytes: isDir ? 0 : max(0, endOfFile)
                        ))
                    }
                }

                if nextOffset == 0 || nextOffset > buf.count - pos { break }
                pos += nextOffset
            }
        }

        return results
    }

    // MARK: - Create Folder / Exists / Upload

    func createFolder(share: String, parentRelativePath: String, folderName: String) throws -> String {
        guard let validated = FileHelpers.validateFolderName(folderName) else {
            throw SmbError.invalidFolderName
        }
        try treeConnect(share: share)
        defer { try? treeDisconnect() }

        let parent = FileHelpers.normalizePath(parentRelativePath)
        let newRel = parent.isEmpty ? validated : "\(parent)/\(validated)"
        let (st, fid) = try smbCreate(
            path: newRel,
            desiredAccess: 0x00100081,
            fileAttributes: Self.fileAttrDirectory,
            shareAccess: 0x07,
            createDisposition: 2, // FILE_CREATE
            createOptions: 0x00000001 // FILE_DIRECTORY_FILE
        )
        if st == Self.statusSuccess {
            try? smbClose(fileId: fid)
            return newRel
        } else if st == Self.statusObjectNameCollision {
            return newRel
        } else {
            throw SmbError.ntStatus(st, "フォルダ作成失敗")
        }
    }

    func fileExistsConnected(relativePath: String) throws -> Bool {
        let (st, fid) = try smbCreate(
            path: relativePath,
            desiredAccess: 0x00000080, // FILE_READ_ATTRIBUTES
            fileAttributes: 0,
            shareAccess: 0x07,
            createDisposition: 1, // FILE_OPEN
            createOptions: 0
        )
        if st == Self.statusSuccess {
            try? smbClose(fileId: fid)
            return true
        }
        if st == Self.statusObjectNameNotFound || st == Self.statusObjectPathNotFound {
            return false
        }
        return false
    }

    func resolveUniqueNameConnected(parentRelativePath: String, baseName: String) throws -> String {
        let cleanParent = FileHelpers.normalizePath(parentRelativePath)
        let parts = FileHelpers.splitFileName(baseName)
        var candidate = baseName
        var counter = 1
        while counter <= 999 {
            let rel = cleanParent.isEmpty ? candidate : "\(cleanParent)/\(candidate)"
            if try !fileExistsConnected(relativePath: rel) {
                return candidate
            }
            candidate = "\(parts.stem)_\(counter)\(parts.ext)"
            counter += 1
        }
        return "\(parts.stem)_\(Int(Date().timeIntervalSince1970 * 1000))\(parts.ext)"
    }

    func uploadFileConnected(
        localURL: URL,
        parentRelativePath: String,
        targetName: String
    ) throws {
        let cleanParent = FileHelpers.normalizePath(parentRelativePath)
        let remotePath = cleanParent.isEmpty ? targetName : "\(cleanParent)/\(targetName)"

        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: localURL)
        } catch {
            throw SmbError.localFileError(targetName)
        }
        defer { try? handle.close() }

        let (st, fid) = try smbCreate(
            path: remotePath,
            desiredAccess: 0x00100082, // FILE_WRITE_DATA | FILE_READ_ATTRIBUTES | SYNCHRONIZE
            fileAttributes: 0x80,      // FILE_ATTRIBUTE_NORMAL
            shareAccess: 0x07,
            createDisposition: 5,      // FILE_OVERWRITE_IF
            createOptions: 0x00000040  // FILE_NON_DIRECTORY_FILE
        )
        guard st == Self.statusSuccess, fid.count == 16 else {
            throw SmbError.ntStatus(st, "ファイル作成失敗 (\(targetName))")
        }
        defer { try? smbClose(fileId: fid) }

        let chunkSize = max(4096, min(Int(maxWriteSize), options.writeChunkSizeCap))
        var fileOffset: UInt64 = 0

        while true {
            let data = (try? handle.read(upToCount: chunkSize)) ?? nil
            guard let chunk = data, !chunk.isEmpty else { break }

            let bytes = [UInt8](chunk)
            var w = ByteWriter()
            w.writeU16LE(49)  // StructureSize
            w.writeU16LE(112) // DataOffset (64 + 48)
            w.writeU32LE(UInt32(bytes.count))
            w.writeU64LE(fileOffset)
            w.writeBytes(fid)
            w.writeU32LE(0) // Channel
            w.writeU32LE(0) // RemainingBytes
            w.writeU16LE(0) // WriteChannelInfoOffset
            w.writeU16LE(0) // WriteChannelInfoLength
            w.writeU32LE(0) // Flags
            w.writeBytes(bytes)

            let (_, resp) = try sendAndReceive(command: Self.cmdWrite, body: w.bytes, treeId: treeId)
            guard resp.status == Self.statusSuccess else {
                throw SmbError.ntStatus(resp.status, "アップロード書き込み失敗 (\(targetName))")
            }
            fileOffset &+= UInt64(bytes.count)
        }
    }
}
