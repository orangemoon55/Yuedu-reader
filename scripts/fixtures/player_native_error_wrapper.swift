import Foundation

/// The test driver extracts the REAL AVError declaration and both REAL NSError
/// initializers from vendored KSPlayer. Only av_strerror's display-string adapter
/// is stubbed; no manual NativeIO/NativeCodec NSError is used as test input.
@main struct NativeErrorWrapperFixture {
    static func main() {
        let sockets: [POSIXErrorCode] = [.ETIMEDOUT, .ECONNRESET, .ECONNABORTED,
            .ECONNREFUSED, .ENETUNREACH, .EHOSTUNREACH, .ENETDOWN, .ENOTCONN, .EPIPE]
        let http: [Int32] = [-808465656, -825242872, -858797304, -875574520,
                             -1482175736, -1482175992]
        for wrapper in [KSPlayerErrorCode.formatOpenInput, .readFrame, .formatSeek] {
            precondition(wrapper.description != "unknown")
            func normalized(_ code: Int32) -> NSError {
                // Same constructor used by MEPlayerItem at avformat_open_input /
                // av_read_frame failure. Verify it REALLY wraps a Swift AVError.
                let raw = NSError(errorCode: wrapper, avErrorCode: code)
                precondition((raw.userInfo[NSUnderlyingErrorKey] as? AVError)?.code == code)
                let outer = NSError(domain: "test.outer", code: 1,
                    userInfo: [NSUnderlyingErrorKey: raw, "preserved": "metadata"])
                let result = KSPlayerErrorNormalization.normalize(outer)
                let wrapped = result.userInfo[NSUnderlyingErrorKey] as! NSError
                let native = wrapped.userInfo[NSUnderlyingErrorKey] as! NSError
                precondition(wrapped.domain == KSPlayerErrorDomain && wrapped.code == wrapper.rawValue)
                precondition(native.domain == "KSPlayer.NativeIO" && native.code == Int(code))
                precondition(result.userInfo["preserved"] as? String == "metadata")
                return result
            }
            for socket in sockets {
                let error = normalized(-socket.rawValue)
                precondition(PlaybackDecoderFailurePolicy.classify(error) == .network)
                precondition(PlaybackDropRecovery.isDrop(error))
                var policy = PlaybackDecoderPolicy(); policy.beginMedia()
                precondition(policy.next(after: PlaybackDecoderFailurePolicy.classify(error), available: [.hardware, .software]) == nil)
                precondition(policy.attempted == [.hardware])
            }
            for code in http {
                let error = normalized(code)
                precondition(PlaybackDecoderFailurePolicy.classify(error, terminalDecoder: true) == .http)
                precondition(!PlaybackDropRecovery.isDrop(error))
            }
            for code in [Int32(-1414092869), -POSIXErrorCode.ECANCELED.rawValue] {
                let error = normalized(code)
                precondition(PlaybackDecoderFailurePolicy.classify(error, terminalDecoder: true) == .cancelled)
                precondition(!PlaybackDropRecovery.isDrop(error))
            }
            let unknown = normalized(-5) // EIO alone is not proof of a lost network.
            precondition(PlaybackDecoderFailurePolicy.classify(unknown) == .other)
            precondition(!PlaybackDropRecovery.isDrop(unknown))
        }
        print("PASS: REAL KSPlayer formatOpenInput/readFrame Swift AVError wrapper fixture")
    }
}
