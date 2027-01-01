import Foundation

// Production VideoGesturePolicy, MediaHoldSpeed and controller rate members are
// assembled by test_readcc70_reading.py. Only the engine endpoints are test doubles.
@main
struct Reading70IntegrationFixture {
    static func main() {
        let book = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let other = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let key = VideoDanmakuIdentity.key(bookID: book, chapterIndex: 1)
        assert(key == VideoDanmakuIdentity.key(bookID: book, chapterIndex: 1))
        // Same/blank labels in two chapters or routes cannot alias; another book stays separate.
        assert(key != VideoDanmakuIdentity.key(bookID: book, chapterIndex: 2))
        assert(key != VideoDanmakuIdentity.key(bookID: other, chapterIndex: 1))
        assert(!key.contains("http"))

        var hold = MediaHoldSpeed()
        assert(hold.rate == 2 && !hold.locked)
        hold.moved(x: 50, y: 0)
        assert(hold.rate == 2.5 && !hold.locked)
        hold.moved(x: -100, y: 80)
        assert(hold.rate == 1 && hold.locked)
        hold.moved(x: .infinity, y: .nan)
        assert(hold.rate == 1 && hold.locked)
        hold.moved(x: 99999, y: 0)
        assert(hold.rate == 4 && hold.locked)
        hold.moved(x: -99999, y: 0)
        assert(hold.rate == 0.5)

        for usesKS in [true, false] {
            let playback = ReadingRateHarness()
            playback.usesKSPlayer = usesKS
            playback.setRate(1.25)
            playback.setLongPressing(true)
            assert(playback.rate == 1.25 && playback.playbackRate == 2)
            assert(playback.engineRate == 2)
            playback.setBoost(4)
            assert(playback.engineRate == 4 && playback.rate == 1.25)
            playback.setRate(1.5)
            assert(playback.engineRate == 4 && playback.playbackRate == 4)
            playback.setBoost(.nan)
            playback.setBoost(-1)
            assert(playback.playbackRate == 4)
            playback.setLongPressing(false)
            assert(!playback.isLongPressing && playback.playbackRate == 1.5)
            assert(playback.engineRate == 1.5 && playback.player.defaultRate == 1.5)
            playback.phase = .paused
            playback.setBoost(3)
            assert(playback.playbackRate == 3 && playback.engineRate == 1.5)
            playback.setBoost(nil)
            assert(playback.playbackRate == 1.5)
        }
        print("PASS: Reading70IntegrationFixture production identity/hold/rate members")
    }
}
