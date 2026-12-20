import Foundation

/// FFmpeg's AVError is a Swift value. Bridging it straight to NSError loses its
/// Int32 native status (formatOpenInput/readFrame retain that value in userInfo).
/// Normalize at the KSPlayer -> host boundary, before the host classifies it.
/// This is an input cause, not evidence that the video decoder failed.
public enum KSPlayerErrorNormalization {
    public static func normalize(_ error: Error) -> NSError {
        var seen = Set<ObjectIdentifier>()
        return normalize(error, seen: &seen, depth: 0)
    }

    private static func normalize(_ error: Error, seen: inout Set<ObjectIdentifier>, depth: Int) -> NSError {
        // Test the native Swift type BEFORE NSError bridging.
        if let native = error as? AVError {
            return NSError(domain: "KSPlayer.NativeIO", code: Int(native.code))
        }
        let failure = error as NSError
        var details = failure.userInfo
        if depth >= 16 || !seen.insert(ObjectIdentifier(failure)).inserted {
            details.removeValue(forKey: NSUnderlyingErrorKey)
        } else if let cause = details[NSUnderlyingErrorKey] as? Error {
            details[NSUnderlyingErrorKey] = normalize(cause, seen: &seen, depth: depth + 1)
        }
        return NSError(domain: failure.domain, code: failure.code, userInfo: details)
    }
}
