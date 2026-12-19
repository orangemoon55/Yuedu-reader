var clock = FilmEmbeddedDanmakuTime()
clock.update(identity: "A", position: 10, isPlaying: true, rate: 1, at: 100)
precondition(abs(clock.time(at: 100.5) - 10.5) < 0.00001)
precondition(abs(clock.time(at: 110) - 11.25) < 0.00001) // stale publisher freezes
clock.update(identity: "A", position: 10.5, isPlaying: false, rate: 1, at: 100.5)
precondition(clock.time(at: 200) == 10.5) // pause
let beforeSeek = clock.revision
clock.update(identity: "A", position: 30, isPlaying: false, rate: 1, at: 101)
precondition(clock.revision > beforeSeek && clock.time(at: 101) == 30)
let beforeBackwardSeek = clock.revision
clock.update(identity: "A", position: 5, isPlaying: true, rate: 2, at: 102)
precondition(clock.revision > beforeBackwardSeek)
precondition(clock.time(at: 102.5) == 6) // rate
let beforeEpisode = clock.revision
clock.update(identity: "B", position: 5, isPlaying: true, rate: 2, at: 103)
precondition(clock.revision > beforeEpisode) // equal PTS on new episode
clock.update(identity: "B", position: .nan, isPlaying: false, rate: .infinity, at: 104)
precondition(clock.position == 0 && clock.rate == 1 && clock.time(at: 200) == 0)
print("PASS: real production value clock pause/seek/rate/episode/staleness/invalid input")
