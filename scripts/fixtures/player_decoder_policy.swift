import Foundation

@main struct DecoderPolicyFixture {
    static func main() {
        let available: Set<PlaybackDecoderChoice> = [.hardware, .software]
        var policy = PlaybackDecoderPolicy()
        policy.beginMedia()
        precondition(policy.active == .hardware && policy.attempted == [.hardware])
        for failure in [PlaybackFailureKind.network, .http, .cancelled, .protectedContent, .other] {
            precondition(policy.next(after: failure, available: available) == nil)
        }
        precondition(policy.next(after: .decoder, available: available) == .software)
        for _ in 0..<100 { precondition(policy.next(after: .decoder, available: available) == nil) }
        policy.beginMedia()
        precondition(policy.next(after: .decoder, available: [.hardware]) == nil)
        policy.select(.software)
        precondition(policy.choice == .software)
        precondition(policy.next(after: .decoder, available: available) == nil)
        policy.beginMedia()
        precondition(policy.choice == .software && policy.active == .software)
        policy.select(.automatic)
        precondition(policy.next(after: .decoder, available: available) == .software)
        policy.select(.automatic)
        precondition(policy.active == .hardware && policy.attempted == [.hardware])

        func error(_ domain: String, _ code: Int, cause: NSError? = nil) -> NSError {
            NSError(domain: domain, code: code, userInfo: cause.map { [NSUnderlyingErrorKey: $0] } ?? [:])
        }
        let classify = PlaybackDecoderFailurePolicy.classify
        precondition(classify(error("KSPlayerErrorDomain", 13), false) == .decoder)
        precondition(classify(error("KSPlayerErrorDomain", 6), false) == .other)
        precondition(classify(error("unrecognized", 1), false) == .other)
        precondition(classify(error("unrecognized", 1), true) == .decoder)
        precondition(classify(error("KSPlayerErrorDomain", 13, cause: error(NSURLErrorDomain, NSURLErrorTimedOut)), true) == .network)
        precondition(classify(error("KSPlayerErrorDomain", 13, cause: error(NSURLErrorDomain, NSURLErrorCancelled)), true) == .cancelled)
        precondition(classify(CancellationError(), true) == .cancelled)
        precondition(classify(error("KSPlayer.NativeCodec", -858797304), true) == .http)
        precondition(classify(error("KSPlayer.NativeCodec", -1414092869), true) == .cancelled)
        precondition(classify(error("AVFoundationErrorDomain", -11835), true) == .protectedContent)
        print("PASS: production decoder policy fixture")
    }
}
