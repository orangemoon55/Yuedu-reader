import Foundation

/// Catalog-only access for external video surfaces. Reads the *existing* selected
/// subscription copy; never creates Store, resolves media, or adopts playback.
enum EmbeddedDanmakuCatalog {
    static func client() -> CatalogClient? {
        let defaults = YingxiaFilmStorage.defaults
        guard let data = defaults.data(forKey: "subscriptions") else { return nil }
        do {
            let entries = try JSONDecoder().decode([SubscriptionEntry].self, from: data)
            let groups = try defaults.data(forKey: "localSourceGroups").map {
                try JSONDecoder().decode([String: LocalSourceGroup].self, from: $0)
            } ?? [:]
            guard let entry = LocalSourcePolicy.normalized(entries, groups: groups).first(where: {
                $0.enabled && groups[$0.address] != .python
            }) else { return nil }
            let file = YingxiaFilmStorage.applicationSupportDirectory.appending(path: "subscriptions").appending(path: entry.cacheName)
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            let document = LocalEditionPolicy.importedCatalog(try JSONDecoder().decode(Subscription.self, from: Data(contentsOf: file)))
            guard let site = document.sites.first(where: { $0.raw["catPawOpen"] != nil }) else { return nil }
            return CatalogClient(site: site, origin: document.origin, jarURL: document.spiderURL)
        } catch {
            Diagnostics.shared.record(.warning, "danmaku.embedded", "Cannot read the selected subscription catalog: \(error)")
            return nil
        }
    }
}
