import Foundation

/// Clean-room, non-executing admission checks, not a JavaScript parser or sandbox.
/// Comments/documentation are not credentials. Runtime capability and network
/// restrictions remain authoritative, including for computed/obfuscated code.
enum CodaLXImportValidation {
    private struct Token {
        let value: String
        let literal: Bool
    }
    static func validate(_ text: String) throws {
        let content = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !content.isEmpty else { throw CodaDeviceMediaError.emptyScript }
        guard !text.contains("\0") else { throw CodaDeviceMediaError.scriptEncoding }
        let tokens = scan(text)
        // Event names may be computed by ordinary JS obfuscators. Admission is
        // inert: LX declarations/handler and providers are verified only after
        // explicit trust inside the isolated runtime, never by keyword presence.
        let hasLX = tokens.contains(where: { !$0.literal && $0.value == "lx" })
            || tokens.indices.contains(where: { i in
                i + 3 < tokens.count && !tokens[i].literal
                    && ["globalThis", "window"].contains(tokens[i].value)
                    && tokens[i + 1].value == "[" && tokens[i + 2].value == "lx"
                    && tokens[i + 3].value == "]"
            })
        let classic = hasLX
            && tokens.contains(where: { $0.value == "request" || $0.value == "EVENT_NAMES" })
        let commonJS = tokens.contains(where: { !$0.literal && $0.value == "module" })
            && tokens.contains(where: { $0.value == "exports" })
            && tokens.contains(where: { $0.value == "sources" })
            && tokens.contains(where: { $0.value == "musicUrl" })
        guard classic || commonJS else {
            throw CodaDeviceMediaError.unsupportedLXScript
        }
        // Generic sign/signature variables are often algorithm labels, not secrets.
        // Auth-bearing URLs remain prohibited below and by the native HTTP policy.
        let sensitive: Set<String> = ["authorization", "cookie", "password", "secret", "apikey", "accesstoken", "refreshtoken", "token", "credential"]
        let unavailable: Set<String> = ["localStorage", "sessionStorage", "indexedDB", "XMLHttpRequest", "WebSocket", "importScripts"]
        for i in tokens.indices {
            let token = tokens[i]
            if !token.literal && unavailable.contains(token.value) {
                throw CodaDeviceMediaError.unsupportedScriptAPI
            }
            if !token.literal && token.value == "document", i + 2 < tokens.count,
               [".", "["].contains(tokens[i + 1].value), tokens[i + 2].value == "cookie" {
                throw CodaDeviceMediaError.unsupportedScriptAPI
            }
            let key = token.value.lowercased().filter { $0.isLetter || $0.isNumber }
            if sensitive.contains(key), i + 2 < tokens.count,
               [":", "="].contains(tokens[i + 1].value), tokens[i + 2].literal,
               !tokens[i + 2].value.isEmpty {
                throw CodaDeviceMediaError.scriptCredentials
            }
            if token.literal {
                let value = token.value.removingPercentEncoding ?? token.value
                let forbidden = #"(?i)https?://[^\s'\"<>]*(?:@|[?&](?:token|sign|signature|key|auth|hdnts|hdnea|wssecret|expires)=)"#
                if value.range(of: forbidden, options: .regularExpression) != nil {
                    throw CodaDeviceMediaError.scriptCredentials
                }
            }
        }
    }
    /// Small lexical view: quoted contents stay data; comments never satisfy LX
    /// hints. Template interpolation/regex semantics are deliberately not inferred.
    private static func scan(_ text: String) -> [Token] {
        let chars = Array(text.unicodeScalars)
        var i = 0
        var result: [Token] = []
        func word(_ c: Unicode.Scalar) -> Bool {
            CharacterSet.alphanumerics.contains(c) || c == "_" || c == "$"
        }
        while i < chars.count {
            let c = chars[i]
            if CharacterSet.whitespacesAndNewlines.contains(c) || c == "\u{FEFF}" { i += 1; continue }
            if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                i += 2
                while i < chars.count && chars[i] != "\n" && chars[i] != "\r" { i += 1 }
                continue
            }
            if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i = min(chars.count, i + 2)
                continue
            }
            if c == "'" || c == "\"" || c == "`" {
                let quote = c
                i += 1
                var value = ""
                while i < chars.count && chars[i] != quote {
                    if chars[i] == "\\", i + 1 < chars.count {
                        i += 1
                        // Decode common escaped key/URL characters without evaluation.
                        if chars[i] == "u" || chars[i] == "x" {
                            let count = chars[i] == "u" ? 4 : 2
                            if i + count < chars.count {
                                let hex = chars[(i + 1)...(i + count)].map(String.init).joined()
                                if let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) {
                                    value.unicodeScalars.append(scalar); i += count + 1; continue
                                }
                            }
                        }
                    }
                    value.unicodeScalars.append(chars[i]); i += 1
                }
                if i < chars.count { i += 1 }
                result.append(Token(value: value, literal: true)); continue
            }
            if word(c) {
                var value = ""
                while i < chars.count && word(chars[i]) { value.unicodeScalars.append(chars[i]); i += 1 }
                result.append(Token(value: value, literal: false)); continue
            }
            result.append(Token(value: String(c), literal: false)); i += 1
        }
        return result
    }
}
