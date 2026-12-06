import Foundation

/// A snapshot supplied by the host's existing settings/store. This package owns no settings UI,
/// source store or JS runtime. HYW credentials are never persisted or logged by this facade.
public struct YingxiaMusicConfiguration: Sendable, Equatable {
    public var quality: MusicQualityPreference
    public var enabledProviders: Set<MusicProviderID>
    public var hywKey: String
    public var resolutionBudget: TimeInterval
    public var lookupDelay: TimeInterval
    public var searchesCompanionCatalogs: Bool

    public static let builtinProviders: Set<MusicProviderID> = [.migu, .nianxin, .vkeys, .gdstudio, .xinghai, .hyw]
    public static let defaultEnabledProviders: Set<MusicProviderID> = builtinProviders.union([.lx])

    public init(quality: MusicQualityPreference = .losslessPreferred,
                enabledProviders: Set<MusicProviderID> = YingxiaMusicConfiguration.defaultEnabledProviders,
                hywKey: String = "", resolutionBudget: TimeInterval = 15,
                lookupDelay: TimeInterval = 2.5, searchesCompanionCatalogs: Bool = true) {
        self.quality = quality; self.enabledProviders = enabledProviders
        self.hywKey = hywKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.resolutionBudget = resolutionBudget; self.lookupDelay = lookupDelay
        self.searchesCompanionCatalogs = searchesCompanionCatalogs
    }

    public init(preferences: MusicPreferences) {
        self.init(quality: preferences.quality,
                  enabledProviders: Self.defaultEnabledProviders.subtracting(preferences.disabled),
                  hywKey: preferences.hywKey)
    }

    /// All six toggles default on, as in the official pre-removal revision. HYW remains ineffective
    /// until the host provides its user-owned key. LX additionally requires an injected provider.
    public func enabled(_ id: MusicProviderID) -> Bool {
        enabledProviders.contains(id) && (id != .hyw || !hywKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    public func makeProviders(lxProvider: (any MusicStreamProvider)? = nil,
                              transport: any MusicTransport = URLSessionMusicTransport(),
                              health: MusicHealth = .shared) -> [any MusicStreamProvider] {
        var providers: [any MusicStreamProvider] = []
        if enabled(.migu) { providers.append(MiguProvider(transport: transport)) }
        if enabled(.nianxin) { providers.append(NianxinProvider(transport: transport)) }
        if enabled(.vkeys) { providers.append(VKeysProvider(transport: transport)) }
        if enabled(.gdstudio) { providers.append(GDStudioProvider(transport: transport, health: health)) }
        if enabled(.hyw) { providers.append(HYWProvider(key: hywKey, transport: transport)) }
        if enabled(.lx), let lxProvider, lxProvider.id == .lx { providers.append(lxProvider) }
        if enabled(.xinghai) { providers.append(XinghaiProvider(transport: transport, health: health)) }
        return providers
    }

    public func makeResolver(lxProvider: (any MusicStreamProvider)? = nil,
                             transport: any MusicTransport = URLSessionMusicTransport(),
                             health: MusicHealth = .shared,
                             prober: MusicProber? = nil) -> MusicResolver {
        let catalogs = Self.defaultCatalogs(transport: transport, health: health)
        return MusicResolver(routes: .current, providers: makeProviders(lxProvider: lxProvider, transport: transport, health: health),
                             prober: prober ?? MusicProber(transport: transport), health: health,
                             companions: searchesCompanionCatalogs ? MusicCompanionFinder(catalogs: catalogs) : nil,
                             budget: max(0, resolutionBudget), lookupDelay: max(0, lookupDelay))
    }

    public static func defaultCatalogs(transport: any MusicTransport = URLSessionMusicTransport(),
                                       health: MusicHealth = .shared) -> [any MusicCatalogSource] {
        MusicSearchModel.defaultCatalogs(transport: transport, health: health)
    }
}

/// Stable route type retained from the current upstream. Historical primaries are unchanged;
/// Xinghai is deliberately moved behind every other fallback, including host-provided LX.
public struct MusicRoutes: Sendable {
    public struct Route: Hashable, Sendable {
        public var platform: MusicPlatform
        public var provider: MusicProviderID
        public init(_ platform: MusicPlatform, _ provider: MusicProviderID) {
            self.platform = platform; self.provider = provider
        }
    }
    public var order: [Route]
    public var primaries: Int
    public init(order: [Route], primaries: Int) { self.order = order; self.primaries = primaries }
    public static var current: MusicRoutes {
        MusicRoutes(order: [
            Route(.migu, .migu), Route(.kuwo, .nianxin), Route(.qq, .vkeys), Route(.netease, .gdstudio),
            Route(.netease, .nianxin), Route(.qq, .hyw),
            Route(.qq, .lx), Route(.netease, .lx), Route(.kuwo, .lx), Route(.migu, .lx),
            Route(.kuwo, .xinghai), Route(.netease, .xinghai)
        ], primaries: 4)
    }
    func isPrimary(_ candidate: MusicCandidate) -> Bool {
        order.prefix(primaries).contains(Route(candidate.platform, candidate.provider))
    }
}

/// Upstream preference shape with both current per-channel keys and historical `hywKey` access.
/// Secret persistence is intentionally delegated to the host. `save` writes non-secret choices only.
public struct MusicPreferences: Equatable, Sendable {
    public var quality: MusicQualityPreference
    public var disabled: Set<MusicProviderID>
    public var keys: [String: String]
    public var hywKey: String {
        get { key(.hyw) }
        set { keys[MusicProviderID.hyw.rawValue] = newValue }
    }
    public init(quality: MusicQualityPreference = .losslessPreferred, disabled: Set<MusicProviderID> = [],
                keys: [String: String] = [:], hywKey: String? = nil) {
        self.quality = quality; self.disabled = disabled; self.keys = keys
        if let hywKey { self.keys[MusicProviderID.hyw.rawValue] = hywKey }
    }
    public func key(_ id: MusicProviderID) -> String { (keys[id.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    public func enabled(_ id: MusicProviderID) -> Bool { !disabled.contains(id) && (id != .hyw || !key(id).isEmpty) }
    public static func load(_ defaults: UserDefaults = .standard) -> MusicPreferences {
        MusicPreferences(quality: defaults.string(forKey: "musicQuality").flatMap(MusicQualityPreference.init(rawValue:)) ?? .losslessPreferred,
                         disabled: Set((defaults.stringArray(forKey: "musicDisabledProviders") ?? []).map(MusicProviderID.init(rawValue:))))
    }
    public func save(_ defaults: UserDefaults = .standard) {
        defaults.set(quality.rawValue, forKey: "musicQuality")
        defaults.set(disabled.map(\.rawValue).sorted(), forKey: "musicDisabledProviders")
    }
}

// Music-only localization fallback. Host UI may localize the public display names itself.
enum L10n {
    static func text(_ key: String, _ arguments: CVarArg...) -> String {
        arguments.isEmpty ? key : String(format: key, locale: Locale.current, arguments: arguments)
    }
}
