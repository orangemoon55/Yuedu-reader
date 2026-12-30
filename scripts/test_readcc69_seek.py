"""ReadCC 69 seek contracts. Swift tests exercise the actual plan, queue and
aggregate methods with injected players; they do not run Apple media frameworks.
"""
from pathlib import Path
import re, shutil, subprocess, tempfile, unittest

FILM = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI'
UI = FILM / 'Sources/YingxiaFilmUI/Upstream'
KS = FILM / 'Vendor/KSPlayer/Sources/KSPlayer'
ME = KS / 'MEPlayer'
ITEM = (ME / 'MEPlayerItem.swift').read_text()
SOURCE = (ME / 'MEPlaybackSource.swift').read_text()
TRACK = (ME / 'MEPlayerItemTrack.swift').read_text()
PLAYER = (ME / 'KSMEPlayer.swift').read_text()
ENGINE = (UI / 'KSPlaybackEngine.swift').read_text()
SESSION = (UI / 'IOSPlaybackSession.swift').read_text()

def block(src, start, end):
    i = src.index(start)
    return src[i:src.index(end, i+len(start))]

PLAN = block(ITEM, 'struct KSSeekPlan {', 'public final class MEPlayerItem:')
EXECUTE = block(ITEM, 'private func performSeek(', 'private func seekDemux(')
QUEUE = block(ENGINE, '    func seek(to requested:', '    func selectVideo(')
AGGREGATE = block(SOURCE, '    func shutdown() {', '    @discardableResult func select(')

class Seek69(unittest.TestCase):
    def order(self, src, *pieces):
        prev = -1
        for piece in pieces:
            prev = src.index(piece, prev+1)

    def test_plan_keeps_keyframe_and_requested_filter_separate(self):
        self.assertIn('options.isAccurateSeek = true', ENGINE)
        self.assertIn('options.isSeekedAutoPlay = false', ENGINE)
        self.assertIn('first == -1, canReposition(first)', PLAN)
        self.assertIn('duration - target <= 1', PLAN)
        self.assertIn('anchor: earlier, destination: target', PLAN)
        self.assertIn('anchor: previous, destination: previous', PLAN)
        self.assertNotIn('options.seekFlags &=', ITEM)
        self.assertIn('maxTime = options.isAccurateSeek ? timestamp', ITEM)
        self.assertIn('!options.isAccurateSeek && delta > 2', ITEM)
        self.assertIn('avformat_seek_file(format, -1, minTime, timestamp, maxTime, flags)', ITEM)
        self.assertIn('status == -1 || status == AVError.invalidArgument.code || status == AVError.outOfRange.code', EXECUTE)
        self.order(EXECUTE, 'guard plan.outcome != .failed', 'warmDolbyMetadata(at: plan.anchor)',
                   'seekDemux(to: plan.anchor', 'guard result >= 0', 'CMTime(seconds: plan.destination',
                   'readerSeek?.generation == request.generation', '$0.seek(time: clock.seconds)',
                   'audioClock.time = clock', 'videoClock.time = clock', 'readerSeek = nil',
                   'setReaderStateLocked(.reading)', 'request.completion(plan.reachedTarget)', 'finishAudioClockSeek(')

    def test_shared_subtitle_demux_restored_before_commit(self):
        self.assertNotRegex(re.sub(r'//[^\n]*', '', ITEM), r'(?<!\.)\bseekTime\b')
        self.assertEqual(EXECUTE.count('readSubtitlePreroll('), 1)
        self.order(EXECUTE, 'move: { anchor in', 'readSubtitlePreroll(at: anchor, request: request)',
                   'guard self.isCurrentSeek(request)', 'seekDemux(to: anchor', 'guard let plan',
                   'guard plan.outcome != .failed', 'injectedSubtitlePackets = subtitlePreroll',
                   'guard committed else', 'publish(packet, to: packet.assetTrack.subtitle)')
        pre = block(ITEM, 'private func readSubtitlePreroll(', 'private func consumesInjected')
        self.assertEqual(pre.count('isCurrentSeek(request)'), 2)
        self.assertIn('av_read_frame(formatCtx, native)', pre)
        self.assertIn('attempts < 512', pre)
        self.assertIn('self.mediaType != .subtitle', TRACK)

    def test_paused_reader_and_old_read_winner(self):
        self.order(ITEM, 'private func withReaderLock', 'condition.lock()', 'defer { condition.unlock() }', 'return body()')
        self.order(ITEM, 'let (state, request) = withReaderLock {', 'while readerState == .paused { condition.wait() }',
                   'return (readerState, readerSeek)', 'switch state', 'performSeek(request)')
        self.assertIn('condition.broadcast()', block(ITEM, 'private func setReaderStateLocked', 'private func transitionReader'))
        self.assertIn('!fromRead || canPublishRead', ITEM)
        self.assertIn('generation == nil || readerSeek?.generation == generation', ITEM)
        self.assertNotIn('seekingCompletionHandler', ITEM)
        read = block(ITEM, 'private func reading()', 'private func publish<')
        self.order(read, 'guard withReaderLock({ canPublishRead })', 'readColorPacket(into:',
                   'guard withReaderLock({ canPublishRead })', 'publish(packet, to: videoTrack)',
                   'withReaderLock {', 'guard canPublishRead', 'setReaderStateLocked(.finished)',
                   'failReader(.init(errorCode: .readFrame, avErrorCode: readResult), fromRead: true)')
        self.order(ITEM, 'private func publish<', 'canPublishRead ? track.outputRenderQueue.generation : nil',
                   'track.putPacket(packet: packet, generation: generation)')
        self.assertEqual(TRACK.count('packet.decodeGeneration = generation'), 2)
        self.assertNotIn('packet.decodeGeneration = outputRenderQueue.generation', TRACK)

    def test_eagain_is_bounded_and_interruptible(self):
        read = block(ITEM, 'private func reading()', 'private func publish<')
        self.order(read, 'var retries = 0', 'readColorPacket(into:',
                   'guard readResult == AVError.tryAgain.code, retries < 20 else { break }',
                   'retries += 1', 'av_packet_unref(corePacket)', 'let retry = withReaderLock',
                   'guard readerState == .reading', 'condition.wait(until: Date(timeIntervalSinceNow: 0.025))',
                   'return readerState == .reading', 'guard retry else { return 0 }')
        self.assertIn('if readResult == AVError.eof.code', read)
        self.assertIn('.readFrame, avErrorCode: readResult', read)

    def test_in_flight_worker_exit_cannot_abandon_a_flush(self):
        worker = block(TRACK, 'private func ensureWorker()', '    override func shutdown()')
        self.order(worker, 'workerLock.lock()', 'decodeOperation?.isFinished != false',
                   'operation.completionBlock', 'self.state == .flush', 'self.ensureWorker()',
                   'decodeOperation = operation', 'operationQueue.addOperation(operation)')
        self.order(worker, 'let ending = outputRenderQueue.generation', 'perform(ifGeneration: ending)',
                   'if self.state == .decoding && self.isEndOfFile', 'self.state = .finished')
        self.order(worker, 'override func seek(', 'packetQueue.flush()', 'super.seek(time: time)', 'ensureWorker()')

    def test_queued_native_failure_requires_current_track(self):
        self.assertIn('"KSPlayer.DecodeGeneration": NSNumber(value: generation)', TRACK)
        self.assertIn('videoTrack?.outputRenderQueue.generation == token.uint64Value', ITEM)
        self.assertIn('!isClosedOrFailed && primary.acceptsDecoderFailure(error)', SOURCE)
        self.order(ENGINE, 'options.onVideoDecoderFailed', 'Task { @MainActor', 'self.openID == activeOpen',
                   'self.core?.acceptsDecoderFailure(cause) == true', 'terminalDecoder: true, cause: cause')
        self.assertIn('options.allowsVideoSoftwareFallback = false', ENGINE)

    def test_aggregate_terminal_and_reentrancy(self):
        self.order(AGGREGATE, 'seekGeneration &+= 1; seekPending', 'previous?(false)',
                   'submissionLock.lock()', 'seekGeneration == generation', 'primary.seek(time:',
                   'seekGeneration == generation', 'companion?.seek(time:')
        self.order(AGGREGATE, 'if !seekSucceeded, companion != nil { failed = true', 'shutdown()',
                   'delegate?.sourceDidFailed', 'completion(result)')
        self.order(PLAYER, 'playerItem.seek(time: seekTime)', '!self.playerItem.isClosedOrFailed',
                   'self.seekPictureRevision == pictureRevision', 'self.audioOutput.flush()', 'completion(result)')
        self.assertIn('!failedSource, !playerItem.isClosedOrFailed', PLAYER)
        self.order(QUEUE, 'pendingSeek = request', 'previous?.completion(false)', 'self.openID == opening',
                   'self.pendingSeek?.sequence == request.sequence', 'if currentSeek == nil',
                   'if player.hasFailed', 'self.cancelSeeks()', 'request.completion(succeeded && !superseded)',
                   'self.currentSeek == nil', 'self.wantsPlaying { player.play() }', 'player.pause()')
        self.order(ENGINE, 'func finish(player:', 'failedVideo = true', 'cancelSeeks()',
                   'guard owns(player), openID == opening', 'onFinish?(error.map')

    def test_rollback_and_routing(self):
        self.assertIn('!self.engine.seeking, !self.engine.inputFailed, self.error == nil', SESSION)
        self.assertIn('engine.isReady, !engine.inputFailed, pendingResume == nil', SESSION)
        self.assertIn('if kind == .decoder, playing != nil', SESSION)
        self.assertIn('if kind == .network, PlaybackDropRecovery.isDrop(failure)', SESSION)
        d = (KS / 'AVPlayer/PlayerDefines.swift').read_text()
        self.assertIn('case subtitleParamsEmpty\n    case formatSeek\n}',d)
        for case in ['readFrame','formatSeek','codecAudioSendPacket','codecVideoSendPacket']:
            self.assertRegex(d,rf'case \.{case}:\s+return "(?!unknown)[^"]+"')
        self.assertIn('KSPlayerErrorCode.formatOpenInput, .readFrame, .formatSeek',
            (Path(__file__).parent / 'fixtures/player_native_error_wrapper.swift').read_text())

    def test_swift_fixture_uses_actual_declarations(self):
        code = fixture()
        for part in (PLAN, QUEUE, AGGREGATE):self.assertEqual(code.count(part),1)
        self.assertNotIn('@@',code)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc absent: extracted production plan/queue/aggregate NOT executed')
    def test_production_seek(self):
        with tempfile.TemporaryDirectory() as folder:
            src = Path(folder)/'Seek.swift'; exe=src.with_suffix('')
            src.write_text(fixture())
            subprocess.run(['swiftc','-swift-version','5','-parse-as-library',str(src),'-o',str(exe)],check=True,timeout=120)
            subprocess.run([str(exe)],check=True,timeout=25)

def fixture():
    return (r'''import Foundation
@@PLAN@@
class MockNative {
    var currentPlaybackTime = 0.0, displayedVideoTime = 0.0
    var hasFailed = false, seekable = true
    var submissions: [Double] = []
    var pending: [(Bool) -> Void] = []
    var events: [String] = []
    var delegate: MockNative?
    func seek(time: Double, completion: @escaping (Bool) -> Void) {
        submissions.append(time); pending.append(completion)
    }
    func complete(_ success: Bool, at effective: Double) {
        currentPlaybackTime = effective; pending.removeFirst()(success)
    }
    func shutdown() { events.append("shutdown") }
    func sourceDidFailed(error: NSError) { events.append("failed") }
    func pause() { events.append("pause") }
    func play() { events.append("play") }
    func invalidatePicture(at time: Double) {}
}
struct Diagnostics {
    enum Level { case info, warning }
    static let shared = Diagnostics()
    func record(_ level: Level, _ tag: String, _ line: String) {}
}
final class Aggregate {
    let primary = MockNative()
    let companion: MockNative?
    let delegate = Optional(MockNative())
    let lock = NSLock(), submissionLock = NSRecursiveLock()
    var opened = Set<Int>(), ended = Set<Int>(), loads = [Int:Int]()
    var failed = false, closed = false, seekSucceeded = true
    var seekGeneration: UInt64 = 0, seekPending = Set<Int>()
    var requestedSeekTime: TimeInterval?, failedPlaybackTime: TimeInterval?
    var seekCompletion: ((Bool) -> Void)?
    var inputCount: Int { companion == nil ? 1 : 2 }
    init(_ dual: Bool) { companion = dual ? MockNative() : nil }
@@AGGREGATE@@
}
@MainActor final class Engine {
    var core: MockNative? = MockNative(), pipPresenter: MockNative?
    var mediaID: String? = "old", openID = UUID()
    var isReady = true, failedVideo = false, wantsPlaying = true
    var seekSequence = 0, renderingTimeline = 0, position = 0.0, duration = 100.0
    var pendingTrackSelections = [String]()
    func clearSubtitleOutput() {}
    func applyPendingTrackSelections() {}
    func sample() {}
    static func finite(_ x: Double) -> Double { x.isFinite ? max(0,x) : 0 }
@@REQUEST@@
    private var currentSeek: SeekRequest?, pendingSeek: SeekRequest?
    func replace() { openID = UUID(); core = MockNative(); position = 0; cancelSeeks() }
@@QUEUE@@
}
@main struct Run {
    @MainActor static func main() async {
        func plan(_ target: Double, _ replies: [Int32?], _ expected: [Double], _ outcome: KSSeekPlan.Outcome?,
                  _ hls: Bool = true, _ can: Bool = true) {
            var calls: [Double] = []
            let result = KSSeekPlan.resolve(target: target, previous: 3, duration: 10, accurate: true, hls: hls,
                canReposition: { can && $0 == -1 }, move: { point in
                    calls.append(point); return replies[calls.count-1]
                })
            precondition(calls == expected && result?.outcome == outcome)
            if let result {
                precondition(result.reachedTarget == (outcome == .target || outcome == .tail))
                precondition(result.destination == (result.reachedTarget ? target : 3))
                if outcome == .tail { precondition(result.anchor == max(0,target-1)) }
            }
        }
        plan(9.75,[0],[9.75],.target)
        plan(9.75,[-1,0],[9.75,8.75],.tail)
        plan(9.75,[-1,-1,0],[9.75,8.75,3],.restored)
        plan(9.75,[-1,-1,-1],[9.75,8.75,3],.failed)
        plan(9.75,[-1,nil],[9.75,8.75],nil)
        plan(9.75,[-1,0],[9.75,3],.restored,false)
        plan(9.75,[-1],[9.75],.failed,true,false)
        plan(4,[-1,0],[4,3],.restored)
        plan(4,[-1,nil],[4,3],nil)
        plan(4,[nil],[4],nil)
        plan(3,[-1],[3],.failed)
        for status: Int32 in [-1414092869,-858797304,-60,-5] { plan(9.75,[status],[9.75],.failed) }
        for pair in [(true,true),(true,false),(false,true),(false,false)] {
            let a = Aggregate(true); var values: [Bool] = []
            a.seek(time: 22) { values.append($0) }
            a.companion!.complete(pair.1,at: 22); precondition(values.isEmpty)
            a.primary.complete(pair.0,at: 22)
            let success = pair.0 && pair.1
            precondition(values == [success] && a.closed == !success && a.failed == !success)
        }
        let a = Aggregate(false); var first: [Bool] = []
        a.seek(time: 1) { ok in first.append(ok); a.seek(time: 3) { first.append($0) } }
        a.seek(time: 2) { first.append($0) }
        precondition(a.primary.submissions == [1,3] && first == [false,false])
        a.primary.complete(true,at: 1); a.primary.complete(true,at: 3)
        precondition(first == [false,false,true])
        let b = Aggregate(false); var count = 0
        b.seek(time: 4) { _ in count += 1; b.shutdown() }
        b.seek(time: 5) { _ in count += 1 }
        precondition(count == 2 && b.primary.submissions == [4])
        let q = Engine(), native = q.core!; var callbacks: [String] = []
        q.seek(to: 10) { callbacks.append("A:\($0)") }
        q.seek(to: 20) { success in callbacks.append("B:\(success)"); q.seek(to: 40) { callbacks.append("D:\($0)") } }
        q.seek(to: 30) { callbacks.append("C:\($0)") }
        precondition(callbacks == ["B:false","C:false"] && q.position == 40 && native.submissions == [10])
        q.wantsPlaying = false
        native.complete(true,at: 10)
        for _ in 0..<200 where native.submissions.count < 2 { await Task.yield() }
        precondition(native.submissions == [10,40] && native.events.isEmpty && q.position == 40)
        native.complete(false,at: 10)
        for _ in 0..<200 where native.events.isEmpty { await Task.yield() }
        precondition(q.position == 10 && native.events == ["pause"])
        precondition(callbacks == ["B:false","C:false","A:false","D:false"])
        let replace = Engine(), original = replace.core!; var completions = 0
        replace.seek(to: 1) { _ in completions += 1 }
        replace.seek(to: 2) { _ in completions += 1; replace.replace() }
        replace.seek(to: 3) { _ in completions += 1 }
        original.complete(true,at: 1)
        await Task.yield()
        precondition(completions == 3 && replace.position == 0 && replace.core!.submissions.isEmpty)
        let terminal = Engine(), failed = terminal.core!; var cancelled: [Bool] = []
        terminal.seek(to: 10) { cancelled.append($0) }; terminal.seek(to: 20) { cancelled.append($0) }
        failed.hasFailed = true; failed.complete(false,at: 0)
        for _ in 0..<200 where cancelled.count < 2 { await Task.yield() }
        precondition(cancelled == [false,false] && failed.events.isEmpty && failed.submissions == [10] && terminal.wantsPlaying)
        print("PASS: production seek plan, dual inputs, reentry, replacement, rollback, terminal fence")
    }
}
'''.replace('@@PLAN@@', PLAN).replace('@@QUEUE@@', QUEUE).replace('@@AGGREGATE@@', AGGREGATE)
       .replace('@@REQUEST@@', block(ENGINE, '    private struct SeekRequest {', '    @PerceptionIgnored private var currentSeek:')))

if __name__ == '__main__': unittest.main()
