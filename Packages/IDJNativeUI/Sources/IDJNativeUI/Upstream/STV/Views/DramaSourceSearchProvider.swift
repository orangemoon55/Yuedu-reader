import Foundation

@MainActor
enum DramaSourceSearchProvider {
    static func fetch(_ source: DramaSource, keyword: String, page: Int, cursor: String?) async throws -> HGPage {
        try Task.checkCancellation()
        // Recheck enabled/lock/support state when a queued source actually starts.
        guard SourceGate.shared.allSearchSources.contains(source) else {
            throw ProviderError.unsupported("片源已停用、锁定或不支持搜索")
        }
        let result: HGPage
        if source.pluginID != nil {
            result = try await JSVideoProvider(source: source).search(keyword, page: page, cursor: cursor)
        } else if let provider = Sites.provider(source) {
            result = try await provider.search(keyword, page: page)
        } else {
            throw ProviderError.unsupported("片源不支持搜索")
        }
        try Task.checkCancellation()
        return result
    }
}
