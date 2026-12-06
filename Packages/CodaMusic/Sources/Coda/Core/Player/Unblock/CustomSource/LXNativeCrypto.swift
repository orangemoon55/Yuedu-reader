import Foundation
import CommonCrypto
import CryptoKit
import Security
#if canImport(zlib)
import zlib
#endif

/// Crypto bodies ported from official LXScriptRuntime 22bc58e6; bounded by host.
enum LXNativeCrypto {
    static let maximumInputBytes = 256 * 1024
    static let maximumOutputBytes = 2 * 1024 * 1024
    static let maximumZlibSeconds: TimeInterval = 0.05

    /// Cryptographically secure bytes; never fall back to Math.random.
    static func randomBytes(count: Int) -> String? {
        guard (0...maximumInputBytes).contains(count) else { return nil }
        if count == 0 { return "" }
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!)
        }
        return status == errSecSuccess ? bytes.base64EncodedString() : nil
    }

    /// A single bounded member, no trailing data, dictionaries or unbounded expansion.
    /// The deadline is checked between 16 KiB zlib steps, not a promise of preemption.
    static func zlib(data encoded: String, operation: String) -> String? {
        guard encoded.utf8.count <= ((maximumInputBytes + 2) / 3) * 4,
              let input = Data(base64Encoded: encoded), input.count <= maximumInputBytes else { return nil }
        #if canImport(zlib)
        let compress: Bool
        let windowBits: Int32
        switch operation {
        case "gzip": compress = true; windowBits = 31
        case "gunzip": compress = false; windowBits = 31
        case "deflate": compress = true; windowBits = 15
        case "inflate": compress = false; windowBits = 15
        case "deflateRaw": compress = true; windowBits = -15
        case "inflateRaw": compress = false; windowBits = -15
        default: return nil
        }
        guard compress || !input.isEmpty else { return nil }
        var stream = z_stream()
        let initialized = compress
            ? deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
            : inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initialized == Z_OK else { return nil }
        defer { if compress { _ = deflateEnd(&stream) } else { _ = inflateEnd(&stream) } }
        let deadline = ProcessInfo.processInfo.systemUptime + maximumZlibSeconds
        return input.withUnsafeBytes { bytes -> String? in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: bytes.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(bytes.count)
            var output = Data()
            var buffer = [UInt8](repeating: 0, count: 16384)
            while ProcessInfo.processInfo.systemUptime <= deadline {
                let previousInput = stream.avail_in
                let capacity = min(buffer.count, maximumOutputBytes - output.count + 1)
                let status = buffer.withUnsafeMutableBytes { destination -> Int32 in
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    return compress ? deflate(&stream, Z_FINISH) : inflate(&stream, Z_NO_FLUSH)
                }
                let produced = capacity - Int(stream.avail_out)
                guard produced <= maximumOutputBytes - output.count,
                      ProcessInfo.processInfo.systemUptime <= deadline else { return nil }
                output.append(contentsOf: buffer.prefix(produced))
                if status == Z_STREAM_END {
                    guard stream.avail_in == 0 else { return nil }
                    return output.base64EncodedString()
                }
                guard status == Z_OK, produced > 0 || stream.avail_in < previousInput else { return nil }
            }
            return nil
        }
        #else
        return nil
        #endif
    }

    /// `aes-128-cbc` uses PKCS#7 padding; `aes-128-ecb` uses none, like LX.
    static func aesEncrypt(data: String, key: String, iv: String, mode: String) -> String? {
        let expectedKeyBytes: Int
        switch mode.lowercased() {
        case "aes-128-cbc", "aes-128-ecb": expectedKeyBytes = 16
        case "aes-192-cbc", "aes-192-ecb": expectedKeyBytes = 24
        case "aes-256-cbc", "aes-256-ecb": expectedKeyBytes = 32
        default: return nil
        }
        guard data.utf8.count <= 256 * 1024, let input = Data(base64Encoded: data),
              let keyData = Data(base64Encoded: key), keyData.count == expectedKeyBytes else { return nil }
        let isCBC = mode.lowercased().contains("cbc")
        let ivData = isCBC ? (Data(base64Encoded: iv) ?? Data(count: kCCBlockSizeAES128)) : Data()
        guard !isCBC || ivData.count == kCCBlockSizeAES128 else { return nil }
        var output = Data(count: input.count + kCCBlockSizeAES128)
        let outputCapacity = output.count
        var written = 0
        let options = CCOptions(isCBC ? kCCOptionPKCS7Padding : kCCOptionECBMode)
        let status = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { inBytes in
                keyData.withUnsafeBytes { keyBytes in
                    ivData.withUnsafeBytes { ivBytes in
                        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), options,
                                keyBytes.baseAddress, keyData.count, isCBC ? ivBytes.baseAddress : nil,
                                inBytes.baseAddress, input.count, out.baseAddress, outputCapacity, &written)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return output.prefix(written).base64EncodedString()
    }

    /// Raw (no padding) RSA with a PEM or bare Base64 public key, like LX.
    static func rsaEncrypt(data: String, publicKey: String) -> String? {
        let body = publicKey
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines).joined()
        guard let input = Data(base64Encoded: data), var der = Data(base64Encoded: body) else { return nil }
        der = stripSubjectPublicKeyInfo(der)
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, nil) else { return nil }
        let blockSize = SecKeyGetBlockSize(key)
        guard input.count <= blockSize else { return nil }
        var padded = Data(count: blockSize - input.count)
        padded.append(input)
        guard let encrypted = SecKeyCreateEncryptedData(key, .rsaEncryptionRaw, padded as CFData, nil) else { return nil }
        return (encrypted as Data).base64EncodedString()
    }

    /// SecKey wants PKCS#1; PEM public keys are usually X.509 SubjectPublicKeyInfo.
    private static func stripSubjectPublicKeyInfo(_ der: Data) -> Data {
        let bytes = [UInt8](der)
        // The SPKI header for RSA ends with the BIT STRING tag 0x03, length, 0x00.
        let rsaOID: [UInt8] = [0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01]
        guard let start = (0...max(0, bytes.count - rsaOID.count)).first(where: { index in
            index + rsaOID.count <= bytes.count && Array(bytes[index..<(index + rsaOID.count)]) == rsaOID
        }) else { return der }
        var index = start + rsaOID.count
        while index < bytes.count, bytes[index] != 0x03 { index += 1 }
        guard index + 1 < bytes.count else { return der }
        index += 1
        if bytes[index] & 0x80 != 0 { index += Int(bytes[index] & 0x7f) }
        index += 2 // length byte and the unused-bits byte
        return index < bytes.count ? Data(bytes[index...]) : der
    }
}
