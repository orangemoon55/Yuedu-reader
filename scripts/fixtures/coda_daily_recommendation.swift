// Compiled by test_coda_daily_recommendation.py, not an app target.
// Only transport, provider context/auth flags, and Track are test doubles.
import Foundation

struct TestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure(message) }
}
struct Track: Decodable, Equatable {
    let id: Int
    let name: String
}
enum MusicProvider: Int { case netease, qq, kugou, qishui }
enum MusicProviderError: Error { case unsupported }
final class MusicProviderContext {
    static let shared = MusicProviderContext()
    var current: MusicProvider = .netease
    var ticket = 1
    var requirements = 0
    var checks = 0
    func requireNetease() throws {
        requirements += 1
        guard current == .netease else { throw MusicProviderError.unsupported }
    }
    func check(_ ticket: Int) throws {
        checks += 1
        try expect(ticket == self.ticket, "provider ticket changed")
    }
}
final class QQMusicAuth {
    static let shared = QQMusicAuth()
    var isLoggedIn = false
}
final class PlatformMusicAPI {
    static let shared = PlatformMusicAPI()
    var calls: [String] = []
    var publicTracks: [Track] {
        [Track(id: 800 + MusicProviderContext.shared.current.rawValue, name: "provider-public")]
    }
    let dailyTracks = [Track(id: 900, name: "qq-account")]
    func record(_ name: String) throws {
        calls.append(name)
        try expect(calls.count == 1, "repeated provider call / recursion")
    }
    func recommendations() async throws -> [Track] {
        try record("recommendations")
        return publicTracks
    }
    func qqDailySongs() async throws -> [Track] {
        try record("qqDailySongs")
        try expect(MusicProviderContext.shared.current == .qq && QQMusicAuth.shared.isLoggedIn,
                   "QQ account endpoint used without a QQ login")
        return dailyTracks
    }
}
final class NeteaseClient {
    struct Request { let path: String; let payload: [String: Any] }
    static let shared = NeteaseClient(loggedIn: false, response: #"{"data":[]}"#)
    var isLoggedIn: Bool
    let response: Data
    var requests: [Request] = []
    var decodes = 0
    init(loggedIn: Bool, response: String) {
        isLoggedIn = loggedIn
        self.response = Data(response.utf8)
    }
    func eapi(_ path: String, _ payload: [String: Any] = [:]) async throws -> Data {
        requests.append(Request(path: path, payload: payload))
        try expect(requests.count == 1, "repeated transport call / recursion")
        try expect(path == "/v1/discovery/new/songs" ||
                   (isLoggedIn && path == "/v3/discovery/recommend/songs"),
                   "unexpected route or unauthenticated account endpoint: \(path)")
        return response
    }
    func decoded<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        decodes += 1
        return try JSONDecoder().decode(type, from: data)
    }
}

// INSERT_PRODUCTION_DECLARATIONS

@main
struct DailyRecommendationRegression {
    static let publicResponse = #"{"data":[{"id":22,"name":"second"},{"id":0,"name":"invalid"},{"id":11,"name":"first"},{"id":-5,"name":"invalid-negative"}]}"#
    static let publicTracks = [Track(id: 22, name: "second"), Track(id: 11, name: "first")]
    static let accountResponse = #"{"data":{"dailySongs":[{"id":33,"name":"personal"}]}}"#

    static func reset(_ provider: MusicProvider = .netease, loggedIn: Bool = false,
                      qqLoggedIn: Bool = false, response: String = publicResponse) -> NeteaseClient {
        let context = MusicProviderContext.shared
        context.current = provider
        context.requirements = 0
        context.checks = 0
        context.ticket += 1
        QQMusicAuth.shared.isLoggedIn = qqLoggedIn
        PlatformMusicAPI.shared.calls = []
        NeteaseClient.shared.requests = []
        NeteaseClient.shared.decodes = 0
        return NeteaseClient(loggedIn: loggedIn, response: response)
    }
    static func noSharedClient() throws {
        try expect(NeteaseClient.shared.requests.isEmpty && NeteaseClient.shared.decodes == 0,
                   "injected transport was lost to the shared client")
    }
    static func neteaseRequest(_ client: NeteaseClient, path: String) throws -> NeteaseClient.Request {
        try noSharedClient()
        try expect(PlatformMusicAPI.shared.calls.isEmpty, "NetEase crossed provider boundary")
        try expect(client.requests.count == 1 && client.decodes == 1,
                   "expected exactly one request and decode (no recursion)")
        let request = client.requests[0]
        try expect(request.path == path, "wrong NetEase route: \(request.path)")
        return request
    }
    static func publicRequest(_ client: NeteaseClient, area: Int) throws {
        let request = try neteaseRequest(client, path: "/v1/discovery/new/songs")
        try expect(request.payload.count == 2 && request.payload["areaId"] as? Int == area &&
                   request.payload["total"] as? Bool == true, "wrong public request payload")
        try expect(MusicProviderContext.shared.checks == 1, "public response not ticket-checked")
    }
    static func providerRequest(_ client: NeteaseClient, route: String) throws {
        try noSharedClient()
        try expect(client.requests.isEmpty && client.decodes == 0, "provider unexpectedly used NetEase")
        try expect(PlatformMusicAPI.shared.calls == [route], "wrong or repeated provider route")
        try expect(MusicProviderContext.shared.requirements == 0 && MusicProviderContext.shared.checks == 0,
                   "non-NetEase route acquired NetEase context")
    }

    @MainActor
    static func main() async throws {
        var cases = 0
        for afresh in [false, true] {
            let guest = reset()
            let tracks = try await NeteaseAPI.dailyRecommendSongs(afresh: afresh, using: guest)
            try expect(tracks == publicTracks, "guest must return real homeTopSongs result, in order")
            try publicRequest(guest, area: 0)
            cases += 1

            let account = reset(loggedIn: true, response: accountResponse)
            let personal = try await NeteaseAPI.dailyRecommendSongs(afresh: afresh, using: account)
            try expect(personal == [Track(id: 33, name: "personal")], "lost personalized tracks")
            let request = try neteaseRequest(account, path: "/v3/discovery/recommend/songs")
            try expect(request.payload.count == (afresh ? 1 : 0), "incorrect afresh payload size")
            if afresh { try expect(request.payload["afresh"] as? Bool == true, "missing afresh=true") }
            cases += 1
        }
        for response in [#"{"data":null}"#, #"{}"#, #"{"data":{}}"#, #"{"data":{"dailySongs":[]}}"#] {
            let client = reset(loggedIn: true, response: response)
            let tracks = try await NeteaseAPI.dailyRecommendSongs(using: client)
            try expect(tracks.isEmpty, "empty/new account should return []")
            _ = try neteaseRequest(client, path: "/v3/discovery/recommend/songs")
            cases += 1
        }
        for loggedIn in [false, true] {
            let client = reset(loggedIn: loggedIn)
            let tracks = try await NeteaseAPI.homeTopSongs(areaID: 96, using: client)
            try expect(tracks == publicTracks, "homeTopSongs filtering/order differs")
            try publicRequest(client, area: 96)
            cases += 1
        }
        let empty = reset(response: #"{"data":[]}"#)
        let emptyTracks = try await NeteaseAPI.dailyRecommendSongs(using: empty)
        try expect(emptyTracks.isEmpty, "empty public feed should not retry an account endpoint")
        try publicRequest(empty, area: 0)
        cases += 1
        for loggedIn in [false, true] {
            for qqLoggedIn in [false, true] {
                let client = reset(.qq, loggedIn: loggedIn, qqLoggedIn: qqLoggedIn)
                let tracks = try await NeteaseAPI.dailyRecommendSongs(using: client)
                let platform = PlatformMusicAPI.shared
                try expect(tracks == (qqLoggedIn ? platform.dailyTracks : platform.publicTracks),
                           "QQ returned wrong result")
                try providerRequest(client, route: qqLoggedIn ? "qqDailySongs" : "recommendations")
                cases += 1
            }
        }
        for provider in [MusicProvider.kugou, .qishui] {
            for loggedIn in [false, true] {
                let client = reset(provider, loggedIn: loggedIn, qqLoggedIn: true)
                let tracks = try await NeteaseAPI.dailyRecommendSongs(using: client)
                try expect(tracks == PlatformMusicAPI.shared.publicTracks, "other provider result lost")
                try providerRequest(client, route: "recommendations")
                cases += 1
            }
        }
        for provider in [MusicProvider.qq, .kugou, .qishui] {
            let client = reset(provider, qqLoggedIn: true)
            let tracks = try await NeteaseAPI.homeTopSongs(areaID: 0, using: client)
            try expect(tracks == PlatformMusicAPI.shared.publicTracks, "homeTopSongs provider result lost")
            try providerRequest(client, route: "recommendations")
            cases += 1

            let regional = reset(provider)
            do {
                _ = try await NeteaseAPI.homeTopSongs(areaID: 96, using: regional)
                throw TestFailure("non-NetEase regional request should be unsupported")
            } catch MusicProviderError.unsupported { }
            try expect(PlatformMusicAPI.shared.calls.isEmpty && regional.requests.isEmpty,
                       "unsupported regional request performed transport")
            try noSharedClient()
            cases += 1
        }
        for loggedIn in [false, true] {
            let client = reset(loggedIn: loggedIn, response: #"{"data":42}"#)
            do {
                _ = try await NeteaseAPI.dailyRecommendSongs(using: client)
                throw TestFailure("malformed response should not silently succeed or switch routes")
            } catch is DecodingError { }
            _ = try neteaseRequest(client, path: loggedIn ? "/v3/discovery/recommend/songs" : "/v1/discovery/new/songs")
            cases += 1
        }
        print("PASS \(cases) Swift runtime cases: NetEase account/guest, QQ account/guest, Kugou/Qishui, homeTopSongs; no network")
    }
}
