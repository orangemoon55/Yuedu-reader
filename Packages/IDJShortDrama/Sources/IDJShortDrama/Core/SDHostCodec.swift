// SPDX-License-Identifier: GPL-3.0-only
// Video-host subset adapted from iDuanJu PluginCrypto (hash/HMAC/codec only; no unrelated symbols).
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import CryptoKit

enum SDHostCodec {
    static func decode(_ string: String, encoding: String) throws -> Data {
        switch encoding.lowercased() {
        case "", "utf8", "utf-8": return Data(string.utf8)
        case "base64": guard let d = Data(base64Encoded: string) else { throw SDError.invalid("base64") }; return d
        case "hex":
            guard string.count % 2 == 0, string.utf8.count <= 2 << 20 else { throw SDError.invalid("hex") }
            var data = Data(), index = string.startIndex
            while index < string.endIndex {
                let end = string.index(index, offsetBy: 2)
                guard let b = UInt8(string[index..<end], radix: 16) else { throw SDError.invalid("hex") }
                data.append(b); index = end
            }
            return data
        default: throw SDError.unsupported("编码：" + encoding)
        }
    }
    static func encode(_ data: Data, encoding: String) throws -> String {
        switch encoding.lowercased() {
        case "hex", "": return data.map { String(format: "%02x", $0) }.joined()
        case "base64": return data.base64EncodedString()
        case "utf8", "utf-8": guard let s = String(data: data, encoding: .utf8) else { throw SDError.invalid("UTF8") }; return s
        default: throw SDError.unsupported("编码：" + encoding)
        }
    }
    static func hash(algorithm: String, data: Data, output: String) throws -> String {
        let digest: Data
        switch algorithm.lowercased() {
        case "md5": digest = Data(Insecure.MD5.hash(data: data))
        case "sha1": digest = Data(Insecure.SHA1.hash(data: data))
        case "sha256": digest = Data(SHA256.hash(data: data))
        case "sha512": digest = Data(SHA512.hash(data: data))
        default: throw SDError.unsupported("hash算法")
        }
        return try encode(digest, encoding: output)
    }
    static func hmac(algorithm: String, key: Data, data: Data, output: String) throws -> String {
        let k = SymmetricKey(data: key), digest: Data
        switch algorithm.lowercased() {
        case "sha1": digest = Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: k))
        case "sha256": digest = Data(HMAC<SHA256>.authenticationCode(for: data, using: k))
        case "sha512": digest = Data(HMAC<SHA512>.authenticationCode(for: data, using: k))
        default: throw SDError.unsupported("HMAC算法")
        }
        return try encode(digest, encoding: output)
    }
}
