import Foundation

/// A preference is not a third decoder: Automatic tries the two real backends once.
public enum PlaybackDecoderChoice: String, CaseIterable, Sendable {
    case automatic = "auto", hardware, software
}

/// Per-media round. Explicit selection (including Automatic) starts a new round;
/// readiness/picture callbacks never clear `attempted`, so an input cannot loop.
public struct PlaybackDecoderPolicy: Sendable {
    public private(set) var choice: PlaybackDecoderChoice = .automatic
    public private(set) var active: PlaybackDecoderChoice = .hardware
    public private(set) var attempted: Set<PlaybackDecoderChoice> = []

    public init() {}
    public mutating func beginMedia() { select(choice) }
    public mutating func select(_ next: PlaybackDecoderChoice) {
        choice = next
        active = next == .automatic ? .hardware : next
        attempted = [active]
    }
    public mutating func next(after failure: PlaybackFailureKind,
                              available: Set<PlaybackDecoderChoice>) -> PlaybackDecoderChoice? {
        guard choice == .automatic, failure == .decoder else { return nil }
        guard let next = [PlaybackDecoderChoice.hardware, .software].first(where: {
            available.contains($0) && !attempted.contains($0)
        }) else { return nil }
        attempted.insert(next); active = next
        return next
    }
}

public enum PlaybackFailureKind: Equatable, Sendable {
    case decoder, network, http, cancelled, protectedContent, other
}

/// No localized-text heuristics. A typed terminal decoder callback is evidence;
/// a no-picture timeout alone is not. Transport/HTTP/cancellation/DRM anywhere
/// in the cause chain veto decoder rotation. Unknown errors remain terminal.
public enum PlaybackDecoderFailurePolicy {
    public static func classify(_ error: Error, terminalDecoder: Bool = false) -> PlaybackFailureKind {
        if error is CancellationError { return .cancelled }
        var current: NSError? = error as NSError
        var seen = Set<ObjectIdentifier>()
        var decoder = terminalDecoder, network = false, http = false, protectedContent = false
        while let failure = current, seen.insert(ObjectIdentifier(failure)).inserted, seen.count <= 16 {
            switch failure.domain {
            case NSURLErrorDomain:
                if failure.code == NSURLErrorCancelled { return .cancelled }
                if failure.code == NSURLErrorBadServerResponse { http = true }
                else { network = true }
            case NSCocoaErrorDomain where failure.code == NSUserCancelledError:
                return .cancelled
            case "AVFoundationErrorDomain":
                // AVError: content not authorized/protected, decoder not found,
                // decoder temporarily unavailable, and decode failed respectively.
                if [-11831, -11835].contains(failure.code) { protectedContent = true }
                if [-11833, -11839, -11821].contains(failure.code) { decoder = true }
            case "KSPlayerErrorDomain":
                // KSPlayerErrorCode: find/open codec, video send/receive, unplayable video.
                // Allocation, demux/read, audio, and subtitle failures are not evidence.
                if [9, 10, 11, 13, 17].contains(failure.code) { decoder = true }
            case "KSPlayer.NativeCodec", "KSPlayer.DolbyVision":
                decoder = true
            case "NSOSStatusErrorDomain":
                // VideoToolbox unsupported format / bad data / malfunction / unavailable.
                if [-12906, -12909, -12911, -12913].contains(failure.code) { decoder = true }
            case "CoreMediaErrorDomain":
                if [-15628, -12889].contains(failure.code) { network = true }
                if [401, 403, 404, 410, 429, 500, 502, 503, 504,
                    -12938, -12660, -12661, -12666, -12667].contains(failure.code) { http = true }
            default: break
            }
            // FFmpeg AVERROR_HTTP_* values may arrive under the native cause domain.
            if failure.code == -1414092869 { return .cancelled } // AVERROR_EXIT
            if [-808465656, -825242872, -858797304, -875574520,
                -1482175736, -1482175992].contains(failure.code) { http = true }
            if ["KSPlayer.NativeIO", "KSPlayer.NativeCodec"].contains(failure.domain) {
                if failure.code == -Int(POSIXErrorCode.ECANCELED.rawValue) { return .cancelled }
                if PlaybackDropRecovery.nativeConnectionFailures.contains(failure.code) { network = true }
            }
            current = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if protectedContent { return .protectedContent }
        if http { return .http }
        if network { return .network }
        return decoder ? .decoder : .other
    }
}
