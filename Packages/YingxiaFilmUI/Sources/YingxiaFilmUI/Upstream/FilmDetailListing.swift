#if os(iOS)
import SwiftUI
import YingxiaFilmCore

/// The original listing is presentation data, never an invented TMDB work.
/// It can stay onscreen (with the same file owner) during lookup and retry.
struct FilmDetailListing {
    let video: Video
    let chart: DoubanCatalog.Item?
    let query: String
    let year: Int?
    let kind: TMDBMatch.MediaType?
    let resolving: Bool
    let issue: String?
    let rejected: Bool
    let choices: Int
    let retry: () -> Void
    /// A stale automatic link may be rediscovered; a manual choice may not.
    let automatic: Bool
    let refresh: Bool
    let validated: (TMDBCatalog.Item) async -> Void

    var name: String { query.isEmpty ? video.name : query }
    var overview: String { video.synopsis.trimmingCharacters(in: .whitespacesAndNewlines) }
    var status: String {
        if rejected { return "已关闭此片的自动匹配" }
        if let issue { return issue }
        if choices > 1 { return "有多部候选作品，请选择对应的版本" }
        return choices == 1 ? "请确认是否为同一部作品" : "未找到对应的 TMDB 作品"
    }
}

struct FilmDetailLookupBar: View {
    let listing: FilmDetailListing
    let choose: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            if listing.resolving {
                ProgressView().controlSize(.small)
                Text("正在获取 TMDB 资料…")
            } else {
                Text(listing.status).fixedSize(horizontal: false, vertical: true)
                if !listing.rejected {
                    Button(action: listing.retry) {
                        Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }.accessibilityLabel("重试 TMDB 匹配").accessibilityIdentifier("detail.retryMatch")
                }
            }
            Spacer(minLength: 0)
            Button(action: choose) {
                Text(listing.choices > 0 ? "选择版本" : "手动匹配").fontWeight(.semibold)
                    .fixedSize().padding(.horizontal, 12).frame(height: 32)
                    .background(.white.opacity(0.12), in: Capsule()).frame(minHeight: 44)
            }.accessibilityIdentifier("detail.match")
        }
        .buttonStyle(.plain).font(.footnote).foregroundStyle(.white.opacity(0.88))
        .padding(.horizontal, 18)
    }
}
#endif
