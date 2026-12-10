// Adapted from iDuanJu STV/Plugins/PluginCrypto.swift, pinned 8c7bea88 (GPL-3.0).
import Foundation
import CryptoKit
import CommonCrypto
import Security

/// host.crypto / host.codec / host.m3u8 implementations (pure functions, no I/O).
enum IDJCrypto {
    static func fail(_ m: String) -> IDJRuntimeError { IDJRuntimeError(code: "E_CRYPTO", message: m, stage: "host.crypto") }

    private static func fromHex(_ text: String) -> [UInt8]? {
        let chars = Array(text.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []; bytes.reserveCapacity(chars.count / 2)
        func nibble(_ c: UInt8) -> UInt8? {
            switch c { case 48...57: return c - 48; case 97...102: return c - 87; default: return nil }
        }
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            bytes.append(hi * 16 + lo)
        }
        return bytes
    }

    static func decode(_ s: String, _ enc: String?) throws -> Data {
        switch enc ?? "utf8" {
        case "utf8", "text": return Data(s.utf8)
        case "hex": guard let b = fromHex(s.lowercased()) else { throw fail("hex 不合法") }; return Data(b)
        case "base64":
            var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/").filter { !$0.isWhitespace }
            while t.count % 4 != 0 { t += "=" }
            guard let d = Data(base64Encoded: t) else { throw fail("base64 不合法") }
            return d
        case "latin1": return Data(s.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) })
        default: throw fail("不支持的编码 \(enc!)")
        }
    }

    static func encode(_ d: Data, _ enc: String?) throws -> String {
        switch enc ?? "hex" {
        case "hex": return d.map { String(format: "%02x", $0) }.joined()
        case "base64": return d.base64EncodedString()
        case "utf8", "text": return String(decoding: d, as: UTF8.self)
        case "latin1": return String(d.map { Character(Unicode.Scalar($0)) })
        default: throw fail("不支持的编码 \(enc!)")
        }
    }

    static func hash(alg: String, _ d: Data) throws -> Data {
        switch alg.lowercased() {
        case "md5": return Data(Insecure.MD5.hash(data: d))
        case "sha1": return Data(Insecure.SHA1.hash(data: d))
        case "sha256": return Data(SHA256.hash(data: d))
        case "sha384": return Data(SHA384.hash(data: d))
        case "sha512": return Data(SHA512.hash(data: d))
        default: throw fail("不支持的哈希 \(alg)")
        }
    }

    static func hmac(alg: String, key: Data, _ d: Data) throws -> Data {
        let k = SymmetricKey(data: key)
        switch alg.lowercased() {
        case "md5": return Data(HMAC<Insecure.MD5>.authenticationCode(for: d, using: k))
        case "sha1": return Data(HMAC<Insecure.SHA1>.authenticationCode(for: d, using: k))
        case "sha256": return Data(HMAC<SHA256>.authenticationCode(for: d, using: k))
        case "sha512": return Data(HMAC<SHA512>.authenticationCode(for: d, using: k))
        default: throw fail("不支持的 HMAC \(alg)")
        }
    }

    /// mode cbc | ecb | ctr | gcm. GCM data = ciphertext ‖ 16-byte tag. Optional `aad` for GCM.
    static func aes(encrypt: Bool, mode: String, key: Data, iv: Data?, data: Data, padding: Bool, aad: Data? = nil) throws -> Data {
        guard [16, 24, 32].contains(key.count) else { throw fail("AES key 长度必须是 16/24/32 字节") }
        switch mode.lowercased() {
        case "gcm":
            let k = SymmetricKey(data: key)
            guard let iv, let nonce = try? AES.GCM.Nonce(data: iv) else { throw fail("GCM 需要 iv") }
            if encrypt {
                let box: AES.GCM.SealedBox
                if let aad, !aad.isEmpty {
                    box = try AES.GCM.seal(data, using: k, nonce: nonce, authenticating: aad)
                } else {
                    box = try AES.GCM.seal(data, using: k, nonce: nonce)
                }
                return box.ciphertext + box.tag
            }
            guard data.count >= 16 else { throw fail("GCM 数据太短") }
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: data.dropLast(16), tag: data.suffix(16))
            if let aad, !aad.isEmpty {
                return try AES.GCM.open(box, using: k, authenticating: aad)
            }
            return try AES.GCM.open(box, using: k)
        case "ctr":
            guard let iv, iv.count == 16 else { throw fail("CTR 需要 16 字节 iv") }
            var ref: CCCryptorRef?
            var st = key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
                CCCryptorCreateWithMode(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES),
                                        CCPadding(ccNoPadding), v.baseAddress, k.baseAddress, key.count, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &ref)
            } }
            guard st == kCCSuccess, let ref else { throw fail("AES-CTR 初始化失败 \(st)") }
            defer { CCCryptorRelease(ref) }
            var out = Data(count: data.count)
            var moved = 0
            st = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { i in CCCryptorUpdate(ref, i.baseAddress, data.count, o.baseAddress, data.count, &moved) } }
            guard st == kCCSuccess else { throw fail("AES-CTR 失败 \(st)") }
            return out.prefix(moved)
        case "cbc", "ecb":
            let ecb = mode.lowercased() == "ecb"
            if !ecb { guard let iv, iv.count == 16 else { throw fail("CBC 需要 16 字节 iv") } }
            var opts = CCOptions(padding ? kCCOptionPKCS7Padding : 0)
            if ecb { opts |= CCOptions(kCCOptionECBMode) }
            var out = Data(count: data.count + 16)
            let cap = out.count
            var moved = 0
            let ivData = iv ?? Data(count: 16)
            let st = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { i in key.withUnsafeBytes { k in ivData.withUnsafeBytes { v in
                CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), opts, k.baseAddress, key.count,
                        ecb ? nil : v.baseAddress, i.baseAddress, data.count, o.baseAddress, cap, &moved)
            } } } }
            guard st == kCCSuccess else { throw fail(st == kCCAlignmentError ? "数据长度不是 16 的倍数（检查 padding）" : "AES 失败 \(st)") }
            return out.prefix(moved)
        default: throw fail("不支持的 AES 模式 \(mode)")
        }
    }

    // MARK: RSA (public-key operations only)

    static func publicKey(pem: String) throws -> SecKey {
        let body = pem.components(separatedBy: .newlines).filter { !$0.hasPrefix("-----") }.joined()
        guard var der = Data(base64Encoded: body) else { throw fail("RSA 公钥不是合法 PEM") }
        if pem.contains("BEGIN PUBLIC KEY") { der = try stripSPKI(der) }
        let attrs: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
        var err: Unmanaged<CFError>?
        guard let k = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &err) else { throw fail("RSA 公钥无法导入") }
        return k
    }

    /// SubjectPublicKeyInfo → PKCS#1 RSAPublicKey (contents of the BIT STRING).
    static func stripSPKI(_ d: Data) throws -> Data {
        let b = [UInt8](d)
        var i = 0
        func readLen() throws -> Int {
            guard i < b.count else { throw fail("SPKI length truncated") }
            var value = Int(b[i]); i += 1
            if value & 0x80 != 0 {
                let count = value & 0x7f
                guard count > 0, count <= 4, count <= b.count - i else { throw fail("SPKI length invalid") }
                value = 0
                for _ in 0..<count { value = (value << 8) | Int(b[i]); i += 1 }
            }
            return value
        }
        guard b.count > 20, b[0] == 0x30 else { throw fail("SPKI 格式不对") }
        i = 1; let outer = try readLen()
        guard outer == b.count - i, i < b.count, b[i] == 0x30 else { throw fail("SPKI 格式不对") }
        i += 1; let algorithm = try readLen()
        guard algorithm <= b.count - i else { throw fail("SPKI algorithm truncated") }
        i += algorithm
        guard i < b.count, b[i] == 0x03 else { throw fail("SPKI BIT STRING missing") }
        i += 1; let length = try readLen()
        guard length > 1, length == b.count - i, b[i] == 0 else { throw fail("SPKI BIT STRING invalid") }
        return Data(b[(i + 1)..<(i + length)])
    }

    static func rsaEncrypt(pem: String, data: Data, oaep: Bool) throws -> Data {
        let k = try publicKey(pem: pem)
        var err: Unmanaged<CFError>?
        let alg: SecKeyAlgorithm = oaep ? .rsaEncryptionOAEPSHA1 : .rsaEncryptionPKCS1
        guard let out = SecKeyCreateEncryptedData(k, alg, data as CFData, &err) else { throw fail("RSA 加密失败") }
        return out as Data
    }

    static func rsaVerify(pem: String, data: Data, signature: Data, hash: String) throws -> Bool {
        let k = try publicKey(pem: pem)
        let alg: SecKeyAlgorithm = hash.lowercased() == "sha1" ? .rsaSignatureMessagePKCS1v15SHA1 : .rsaSignatureMessagePKCS1v15SHA256
        return SecKeyVerifySignature(k, alg, data as CFData, signature as CFData, nil)
    }

}
