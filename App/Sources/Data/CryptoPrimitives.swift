import Foundation
import CommonCrypto
import Security

enum CryptoPrimitives {
    static func randomBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return bytes
    }

    static func utf16LE(_ string: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(string.utf16.count * 2)
        for unit in string.utf16 {
            out.append(UInt8(unit & 0xFF))
            out.append(UInt8((unit >> 8) & 0xFF))
        }
        return out
    }

    static func decodeUTF16LE(_ bytes: [UInt8]) -> String {
        var units: [UInt16] = []
        units.reserveCapacity(bytes.count / 2)
        var i = 0
        while i + 1 < bytes.count {
            let lo = UInt16(bytes[i])
            let hi = UInt16(bytes[i + 1]) << 8
            units.append(lo | hi)
            i += 2
        }
        return String(utf16CodeUnits: units, count: units.count)
    }

    static func currentFileTime() -> UInt64 {
        let unixSeconds = Date().timeIntervalSince1970
        let ticks = (unixSeconds + 11_644_473_600.0) * 10_000_000.0
        return ticks > 0 ? UInt64(ticks) : 0
    }

    static func fileTimeToUnixMillis(_ fileTime: UInt64) -> Int64 {
        let epochOffset: UInt64 = 116_444_736_000_000_000
        guard fileTime > epochOffset else { return 0 }
        return Int64((fileTime - epochOffset) / 10_000)
    }

    // RFC 1320 MD4 (for NTLMv2 NT Hash)
    static func md4(_ input: [UInt8]) -> [UInt8] {
        func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 {
            (x << n) | (x >> (32 - n))
        }
        func f(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 {
            (x & y) | (~x & z)
        }
        func g(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 {
            (x & y) | (x & z) | (y & z)
        }
        func h(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 {
            x ^ y ^ z
        }

        let bitLen = UInt64(input.count) * 8
        var msg = input
        msg.append(0x80)
        while msg.count % 64 != 56 {
            msg.append(0)
        }
        for shift in stride(from: 0, to: 64, by: 8) {
            msg.append(UInt8((bitLen >> shift) & 0xFF))
        }

        var a: UInt32 = 0x67452301
        var b: UInt32 = 0xEFCDAB89
        var c: UInt32 = 0x98BADCFE
        var d: UInt32 = 0x10325476

        let s1: [UInt32] = [3, 7, 11, 19]
        let s2: [UInt32] = [3, 5, 9, 13]
        let idx2 = [0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15]
        let s3: [UInt32] = [3, 9, 11, 15]
        let idx3 = [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15]

        var x = [UInt32](repeating: 0, count: 16)
        var offset = 0
        while offset < msg.count {
            for j in 0..<16 {
                let i = offset + j * 4
                x[j] = UInt32(msg[i])
                    | (UInt32(msg[i + 1]) << 8)
                    | (UInt32(msg[i + 2]) << 16)
                    | (UInt32(msg[i + 3]) << 24)
            }
            let aa = a, bb = b, cc = c, dd = d

            for j in 0..<16 {
                let s = s1[j % 4]
                switch j % 4 {
                case 0: a = rotl(a &+ f(b, c, d) &+ x[j], s)
                case 1: d = rotl(d &+ f(a, b, c) &+ x[j], s)
                case 2: c = rotl(c &+ f(d, a, b) &+ x[j], s)
                default: b = rotl(b &+ f(c, d, a) &+ x[j], s)
                }
            }

            for j in 0..<16 {
                let k = idx2[j]
                let s = s2[j % 4]
                switch j % 4 {
                case 0: a = rotl(a &+ g(b, c, d) &+ x[k] &+ 0x5A827999, s)
                case 1: d = rotl(d &+ g(a, b, c) &+ x[k] &+ 0x5A827999, s)
                case 2: c = rotl(c &+ g(d, a, b) &+ x[k] &+ 0x5A827999, s)
                default: b = rotl(b &+ g(c, d, a) &+ x[k] &+ 0x5A827999, s)
                }
            }

            for j in 0..<16 {
                let k = idx3[j]
                let s = s3[j % 4]
                switch j % 4 {
                case 0: a = rotl(a &+ h(b, c, d) &+ x[k] &+ 0x6ED9EBA1, s)
                case 1: d = rotl(d &+ h(a, b, c) &+ x[k] &+ 0x6ED9EBA1, s)
                case 2: c = rotl(c &+ h(d, a, b) &+ x[k] &+ 0x6ED9EBA1, s)
                default: b = rotl(b &+ h(c, d, a) &+ x[k] &+ 0x6ED9EBA1, s)
                }
            }

            a = a &+ aa
            b = b &+ bb
            c = c &+ cc
            d = d &+ dd
            offset += 64
        }

        var out: [UInt8] = []
        out.reserveCapacity(16)
        for word in [a, b, c, d] {
            out.append(UInt8(word & 0xFF))
            out.append(UInt8((word >> 8) & 0xFF))
            out.append(UInt8((word >> 16) & 0xFF))
            out.append(UInt8((word >> 24) & 0xFF))
        }
        return out
    }

    static func hmacMD5(key: [UInt8], data: [UInt8]) -> [UInt8] {
        var mac = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        CCHmac(CCHmacAlgorithm(kCCHmacAlgMD5), key, key.count, data, data.count, &mac)
        return mac
    }

    static func hmacSHA256(key: [UInt8], data: [UInt8]) -> [UInt8] {
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256), key, key.count, data, data.count, &mac)
        return mac
    }

    static func sha512(_ data: [UInt8]) -> [UInt8] {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA512_DIGEST_LENGTH))
        CC_SHA512(data, CC_LONG(data.count), &digest)
        return digest
    }

    static func rc4(key: [UInt8], data: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count)
        var moved = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmRC4),
            0,
            key, key.count,
            nil,
            data, data.count,
            &out, out.count,
            &moved
        )
        if status != kCCSuccess {
            return data
        }
        return Array(out.prefix(moved))
    }

    private static func aes128ECBBlock(key: [UInt8], block: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 16)
        var moved = 0
        let k = key.count >= 16 ? Array(key.prefix(16)) : (key + [UInt8](repeating: 0, count: 16 - key.count))
        _ = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES128),
            CCOptions(kCCOptionECBMode),
            k, 16,
            nil,
            block, 16,
            &out, 16,
            &moved
        )
        return out
    }

    // RFC 4493 AES-128-CMAC (for SMB 3.0 / 3.0.2 / 3.1.1 signing)
    static func aes128CMAC(key: [UInt8], message: [UInt8]) -> [UInt8] {
        func leftShift128(_ b: [UInt8]) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: 16)
            var carry: UInt8 = 0
            for i in stride(from: 15, through: 0, by: -1) {
                out[i] = (b[i] << 1) | carry
                carry = (b[i] >> 7) & 1
            }
            return out
        }

        let zero = [UInt8](repeating: 0, count: 16)
        let l = aes128ECBBlock(key: key, block: zero)
        var k1 = leftShift128(l)
        if (l[0] & 0x80) != 0 { k1[15] ^= 0x87 }
        var k2 = leftShift128(k1)
        if (k1[0] & 0x80) != 0 { k2[15] ^= 0x87 }

        let n = message.isEmpty ? 1 : (message.count + 15) / 16
        let complete = !message.isEmpty && (message.count % 16 == 0)

        var lastBlock = [UInt8](repeating: 0, count: 16)
        let lastStart = (n - 1) * 16
        if complete {
            for i in 0..<16 {
                lastBlock[i] = message[lastStart + i] ^ k1[i]
            }
        } else {
            let rem = message.count - lastStart
            for i in 0..<rem {
                lastBlock[i] = message[lastStart + i]
            }
            lastBlock[rem] = 0x80
            for i in 0..<16 {
                lastBlock[i] ^= k2[i]
            }
        }

        var x = zero
        var y = [UInt8](repeating: 0, count: 16)
        if n > 1 {
            for bIdx in 0..<(n - 1) {
                let start = bIdx * 16
                for i in 0..<16 {
                    y[i] = x[i] ^ message[start + i]
                }
                x = aes128ECBBlock(key: key, block: y)
            }
        }
        for i in 0..<16 {
            y[i] = x[i] ^ lastBlock[i]
        }
        return aes128ECBBlock(key: key, block: y)
    }

    // NIST SP 800-108 Counter Mode KDF for SMB 3.x signing key (L = 128 bits)
    static func smb3KDF(sessionKey16: [UInt8], label: [UInt8], context: [UInt8]) -> [UInt8] {
        var inp: [UInt8] = [0x00, 0x00, 0x00, 0x01]
        inp.append(contentsOf: label)
        inp.append(0x00)
        inp.append(contentsOf: context)
        inp.append(contentsOf: [0x00, 0x00, 0x00, 0x80])
        let full = hmacSHA256(key: sessionKey16, data: inp)
        return Array(full.prefix(16))
    }
}
