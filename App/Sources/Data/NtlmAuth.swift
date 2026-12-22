import Foundation

enum NtlmError: LocalizedError {
    case invalidChallenge
    var errorDescription: String? {
        switch self {
        case .invalidChallenge:
            return "サーバーからのNTLM認証応答が不正です。"
        }
    }
}

enum NtlmAuth {
    private static let ntlmSignature: [UInt8] = Array("NTLMSSP\0".utf8)
    private static let spnegoOID: [UInt8] = [0x2B, 0x06, 0x01, 0x05, 0x05, 0x02]
    private static let ntlmOID: [UInt8] = [0x2B, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0A]

    private static let flagUnicode: UInt32 = 0x00000001
    private static let flagRequestTarget: UInt32 = 0x00000004
    private static let flagNegotiateSign: UInt32 = 0x00000010
    private static let flagNegotiateNTLM: UInt32 = 0x00000200
    private static let flagAlwaysSign: UInt32 = 0x00008000
    private static let flagExtendedSessionSecurity: UInt32 = 0x00080000
    private static let flagTargetInfo: UInt32 = 0x00800000
    private static let flag128: UInt32 = 0x20000000
    private static let flagKeyExch: UInt32 = 0x40000000
    private static let flag56: UInt32 = 0x80000000

    private static func derLength(_ len: Int) -> [UInt8] {
        if len < 0x80 {
            return [UInt8(len)]
        } else if len <= 0xFF {
            return [0x81, UInt8(len)]
        } else if len <= 0xFFFF {
            return [0x82, UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)]
        } else {
            return [0x83, UInt8((len >> 16) & 0xFF), UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)]
        }
    }

    private static func derTLV(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        [tag] + derLength(content.count) + content
    }

    static func wrapSPNEGOInit(ntlmType1: [UInt8]) -> [UInt8] {
        let oidList = derTLV(0x30, derTLV(0x06, ntlmOID))
        let mechTypes = derTLV(0xA0, oidList)
        let mechToken = derTLV(0xA2, derTLV(0x04, ntlmType1))
        let negTokenInit = derTLV(0xA0, derTLV(0x30, mechTypes + mechToken))
        return derTLV(0x60, derTLV(0x06, spnegoOID) + negTokenInit)
    }

    static func wrapSPNEGOResponse(ntlmType3: [UInt8]) -> [UInt8] {
        let responseToken = derTLV(0xA2, derTLV(0x04, ntlmType3))
        return derTLV(0xA1, derTLV(0x30, responseToken))
    }

    static func extractNTLMMessage(from securityBlob: [UInt8]) -> [UInt8]? {
        if let extracted = extractResponseTokenDER(securityBlob),
           extracted.count >= 8,
           Array(extracted.prefix(8)) == ntlmSignature {
            return extracted
        }
        // Fallback scan for NTLMSSP signature
        if securityBlob.count >= 8 {
            for i in 0...(securityBlob.count - 8) {
                if Array(securityBlob[i..<(i + 8)]) == ntlmSignature {
                    return Array(securityBlob[i...])
                }
            }
        }
        return nil
    }

    private static func readDERLength(_ bytes: [UInt8], offset: inout Int) -> Int? {
        guard offset < bytes.count else { return nil }
        let first = Int(bytes[offset])
        offset += 1
        if first < 0x80 { return first }
        let numBytes = first & 0x7F
        guard numBytes > 0, numBytes <= 4, offset + numBytes <= bytes.count else { return nil }
        var len = 0
        for _ in 0..<numBytes {
            len = (len << 8) | Int(bytes[offset])
            offset += 1
        }
        return len
    }

    private static func extractResponseTokenDER(_ bytes: [UInt8]) -> [UInt8]? {
        var idx = 0
        guard idx < bytes.count, bytes[idx] == 0xA1 else { return nil }
        idx += 1
        guard let outerLen = readDERLength(bytes, offset: &idx), idx + outerLen <= bytes.count else { return nil }
        guard idx < bytes.count, bytes[idx] == 0x30 else { return nil }
        idx += 1
        guard let seqLen = readDERLength(bytes, offset: &idx) else { return nil }
        let seqEnd = min(bytes.count, idx + seqLen)
        while idx < seqEnd {
            let tag = bytes[idx]
            idx += 1
            guard let len = readDERLength(bytes, offset: &idx), idx + len <= bytes.count else { return nil }
            if tag == 0xA2 {
                var innerIdx = idx
                guard innerIdx < bytes.count, bytes[innerIdx] == 0x04 else { return nil }
                innerIdx += 1
                guard let octLen = readDERLength(bytes, offset: &innerIdx), innerIdx + octLen <= bytes.count else { return nil }
                return Array(bytes[innerIdx..<(innerIdx + octLen)])
            }
            idx += len
        }
        return nil
    }

    private static func appendU16LE(_ out: inout [UInt8], _ v: UInt16) {
        out.append(UInt8(v & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
    }

    private static func appendU32LE(_ out: inout [UInt8], _ v: UInt32) {
        out.append(UInt8(v & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 24) & 0xFF))
    }

    private static func appendU64LE(_ out: inout [UInt8], _ v: UInt64) {
        for s in stride(from: 0, to: 64, by: 8) {
            out.append(UInt8((v >> s) & 0xFF))
        }
    }

    private static func readU16LE(_ b: [UInt8], _ off: Int) -> UInt16 {
        UInt16(b[off]) | (UInt16(b[off + 1]) << 8)
    }

    private static func readU32LE(_ b: [UInt8], _ off: Int) -> UInt32 {
        UInt32(b[off]) | (UInt32(b[off + 1]) << 8) | (UInt32(b[off + 2]) << 16) | (UInt32(b[off + 3]) << 24)
    }

    static func buildNegotiateType1() -> [UInt8] {
        var msg: [UInt8] = []
        msg.append(contentsOf: ntlmSignature)
        appendU32LE(&msg, 1) // Type 1
        let flags: UInt32 = flagUnicode
            | flagRequestTarget
            | flagNegotiateSign
            | flagNegotiateNTLM
            | flagAlwaysSign
            | flagExtendedSessionSecurity
            | flagTargetInfo
            | flag128
            | flagKeyExch
            | flag56
        appendU32LE(&msg, flags)
        // DomainNameFields (empty)
        appendU16LE(&msg, 0); appendU16LE(&msg, 0); appendU32LE(&msg, 0)
        // WorkstationFields (empty)
        appendU16LE(&msg, 0); appendU16LE(&msg, 0); appendU32LE(&msg, 0)
        return msg
    }

    static func buildAuthenticateType3(
        type1: [UInt8],
        type2: [UInt8],
        username: String,
        password: String,
        domain: String,
        anonymous: Bool
    ) throws -> (message: [UInt8], sessionKey: [UInt8]) {
        guard type2.count >= 32,
              Array(type2.prefix(8)) == ntlmSignature,
              readU32LE(type2, 8) == 2 else {
            throw NtlmError.invalidChallenge
        }

        let challengeFlags = readU32LE(type2, 20)
        let serverChallenge = Array(type2[24..<32])

        var targetInfo: [UInt8] = []
        if type2.count >= 48 {
            let tiLen = Int(readU16LE(type2, 40))
            let tiOff = Int(readU32LE(type2, 44))
            if tiLen > 0 && tiOff >= 0 && tiOff + tiLen <= type2.count {
                targetInfo = Array(type2[tiOff..<(tiOff + tiLen)])
            }
        }

        let useKeyExch = (challengeFlags & flagKeyExch) != 0 && !anonymous

        let respFlags: UInt32 = flagUnicode
            | flagNegotiateNTLM
            | flagAlwaysSign
            | flagExtendedSessionSecurity
            | flagTargetInfo
            | flag128
            | flag56
            | (challengeFlags & flagNegotiateSign)
            | (useKeyExch ? flagKeyExch : 0)

        let domainBytes: [UInt8]
        let userBytes: [UInt8]
        let workstationBytes = CryptoPrimitives.utf16LE("IOSCLIENT")
        let lmResp: [UInt8]
        let ntResp: [UInt8]
        let encRandomKey: [UInt8]
        let exportedSessionKey: [UInt8]

        var hasTimestamp = false
        var serverTimestampBytes: [UInt8] = []
        if !targetInfo.isEmpty {
            var tiIdx = 0
            while tiIdx + 4 <= targetInfo.count {
                let avId = readU16LE(targetInfo, tiIdx)
                let avLen = Int(readU16LE(targetInfo, tiIdx + 2))
                tiIdx += 4
                if avId == 0 { break }
                guard tiIdx + avLen <= targetInfo.count else { break }
                if avId == 0x0007 && avLen == 8 {
                    hasTimestamp = true
                    serverTimestampBytes = Array(targetInfo[tiIdx..<(tiIdx + 8)])
                }
                tiIdx += avLen
            }
        }

        if anonymous || username.isEmpty {
            domainBytes = []
            userBytes = []
            lmResp = [0x00]
            ntResp = []
            encRandomKey = []
            exportedSessionKey = [UInt8](repeating: 0, count: 16)
        } else {
            domainBytes = CryptoPrimitives.utf16LE(domain)
            userBytes = CryptoPrimitives.utf16LE(username)

            let ntHash = CryptoPrimitives.md4(CryptoPrimitives.utf16LE(password))
            let identity = CryptoPrimitives.utf16LE(username.uppercased() + domain)
            let ntv2Hash = CryptoPrimitives.hmacMD5(key: ntHash, data: identity)

            let clientChallenge = CryptoPrimitives.randomBytes(8)
            var tsBytes = serverTimestampBytes
            if tsBytes.count != 8 {
                let ft = CryptoPrimitives.currentFileTime()
                tsBytes = []
                appendU64LE(&tsBytes, ft)
            }

            // Copy server TargetInfo; if MsvAvTimestamp present, include MsvAvFlags=0x0002 + MIC
            var avPairs: [UInt8] = []
            if !targetInfo.isEmpty {
                var tiIdx = 0
                var sawFlags = false
                while tiIdx + 4 <= targetInfo.count {
                    let avId = readU16LE(targetInfo, tiIdx)
                    let avLen = Int(readU16LE(targetInfo, tiIdx + 2))
                    tiIdx += 4
                    if avId == 0 { break }
                    guard tiIdx + avLen <= targetInfo.count else { break }
                    let val = Array(targetInfo[tiIdx..<(tiIdx + avLen)])
                    tiIdx += avLen
                    appendU16LE(&avPairs, avId)
                    if avId == 0x0006 && avLen == 4 && hasTimestamp {
                        sawFlags = true
                        let existingFlags = readU32LE(val, 0)
                        appendU16LE(&avPairs, 4)
                        appendU32LE(&avPairs, existingFlags | 0x00000002)
                    } else {
                        appendU16LE(&avPairs, UInt16(avLen))
                        avPairs.append(contentsOf: val)
                    }
                }
                if hasTimestamp && !sawFlags {
                    appendU16LE(&avPairs, 0x0006)
                    appendU16LE(&avPairs, 4)
                    appendU32LE(&avPairs, 0x00000002)
                }
            }
            // MsvAvEOL
            appendU16LE(&avPairs, 0)
            appendU16LE(&avPairs, 0)

            var temp: [UInt8] = [0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
            temp.append(contentsOf: tsBytes)
            temp.append(contentsOf: clientChallenge)
            temp.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
            temp.append(contentsOf: avPairs)

            let ntProofStr = CryptoPrimitives.hmacMD5(key: ntv2Hash, data: serverChallenge + temp)
            ntResp = ntProofStr + temp

            if hasTimestamp {
                lmResp = [UInt8](repeating: 0, count: 24)
            } else {
                lmResp = CryptoPrimitives.hmacMD5(key: ntv2Hash, data: serverChallenge + clientChallenge) + clientChallenge
            }

            let sessionBaseKey = CryptoPrimitives.hmacMD5(key: ntv2Hash, data: ntProofStr)
            if useKeyExch {
                exportedSessionKey = CryptoPrimitives.randomBytes(16)
                encRandomKey = CryptoPrimitives.rc4(key: sessionBaseKey, data: exportedSessionKey)
            } else {
                exportedSessionKey = sessionBaseKey
                encRandomKey = []
            }
        }

        let includeMIC = hasTimestamp && !anonymous && !username.isEmpty
        let headerSize = includeMIC ? 88 : 72

        let domainOffset = headerSize
        let userOffset = domainOffset + domainBytes.count
        let workstationOffset = userOffset + userBytes.count
        let lmOffset = workstationOffset + workstationBytes.count
        let ntOffset = lmOffset + lmResp.count
        let encKeyOffset = ntOffset + ntResp.count

        var msg: [UInt8] = []
        msg.append(contentsOf: ntlmSignature)
        appendU32LE(&msg, 3) // Type 3

        appendU16LE(&msg, UInt16(lmResp.count)); appendU16LE(&msg, UInt16(lmResp.count)); appendU32LE(&msg, UInt32(lmOffset))
        appendU16LE(&msg, UInt16(ntResp.count)); appendU16LE(&msg, UInt16(ntResp.count)); appendU32LE(&msg, UInt32(ntOffset))
        appendU16LE(&msg, UInt16(domainBytes.count)); appendU16LE(&msg, UInt16(domainBytes.count)); appendU32LE(&msg, UInt32(domainOffset))
        appendU16LE(&msg, UInt16(userBytes.count)); appendU16LE(&msg, UInt16(userBytes.count)); appendU32LE(&msg, UInt32(userOffset))
        appendU16LE(&msg, UInt16(workstationBytes.count)); appendU16LE(&msg, UInt16(workstationBytes.count)); appendU32LE(&msg, UInt32(workstationOffset))
        appendU16LE(&msg, UInt16(encRandomKey.count)); appendU16LE(&msg, UInt16(encRandomKey.count)); appendU32LE(&msg, UInt32(encKeyOffset))
        appendU32LE(&msg, respFlags)

        if includeMIC {
            // Version (8 bytes) + zeroed MIC placeholder (16 bytes)
            msg.append(contentsOf: [0x06, 0x01, 0xB1, 0x1D, 0x00, 0x00, 0x00, 0x0F])
            msg.append(contentsOf: [UInt8](repeating: 0, count: 16))
        }

        msg.append(contentsOf: domainBytes)
        msg.append(contentsOf: userBytes)
        msg.append(contentsOf: workstationBytes)
        msg.append(contentsOf: lmResp)
        msg.append(contentsOf: ntResp)
        msg.append(contentsOf: encRandomKey)

        if includeMIC {
            let mic = CryptoPrimitives.hmacMD5(key: exportedSessionKey, data: type1 + type2 + msg)
            for i in 0..<16 {
                msg[72 + i] = mic[i]
            }
        }

        return (msg, exportedSessionKey)
    }
}
