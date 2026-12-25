import SwiftUI
import Perception
import YingxiaFilmCore

/// A single MRU list, keyed by kind and TMDB identity (not the displayed name).
enum FilmSearchRecent: Codable {
    case title(TMDBCatalog.Item)
    case person(TMDBCatalog.SearchPerson)

    var key: String {
        switch self {
        case .title(let item): return item.key
        case .person(let person): return "person:\(person.id)"
        }
    }

    static func restore(_ data: Data?) -> [Self] {
        guard let data else { return [] }
        let decoder = JSONDecoder()
        let entries = (try? decoder.decode([Self].self, from: data))
            ?? (try? decoder.decode([TMDBCatalog.Item].self, from: data))?.map(Self.title)
            ?? []
        return LocalCatalogSearchPolicy.recent(entries, by: \.key)
    }
}

struct FilmSearchSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .background(.white.opacity(scheme == .dark ? 0.10 : 0.62), in: shape)
            .overlay { shape.strokeBorder(.white.opacity(scheme == .dark ? 0.09 : 0.72), lineWidth: 0.75) }
            .contentShape(shape)
    }
}

struct FilmSearchPersonCard: View {
    let person: TMDBCatalog.SearchPerson
    static func role(_ person: TMDBCatalog.SearchPerson) -> String {
        switch person.department {
        case "Acting": return L10n.text("Actor")
        case "Directing": return L10n.text("Director")
        case nil, "": return L10n.text("People")
        default: return person.department ?? L10n.text("People")
        }
    }
    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 10) {
                PosterImage(url: person.profile, symbol: "person.fill")
                    .frame(width: 80, height: 80).clipShape(Circle())
                VStack(alignment: .leading, spacing: 6) {
                    Text(person.name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                    Text(Self.role(person)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(8).frame(height: 136).modifier(FilmSearchSurface())
        }
    }
}

/// Geometry only: no fake people, sample titles or focusable placeholder rows.
struct FilmSearchSkeleton: View {
    let kind: TMDBCatalog.SearchKind
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme
    private var fill: Color { Color.white.opacity(scheme == .dark ? 0.13 : 0.69) }
    var body: some View {
        HStack(spacing: kind == .person ? 14 : 10) {
            if kind == .person {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(spacing: 0) {
                        Circle().fill(fill).frame(width: 78, height: 78)
                        Capsule().fill(fill).frame(width: 68, height: 9).padding(.top, 11)
                        Capsule().fill(fill).frame(width: 54, height: 8).padding(.top, 8)
                    }
                }
            } else {
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 12).fill(fill).frame(width: 80, height: 120)
                        VStack(alignment: .leading, spacing: 6) {
                            block(15); block(18); block(18).padding(.trailing, 46); block(30)
                        }
                    }.padding(8).frame(width: max(160, min(280, width - 32)), height: 136)
                        .modifier(FilmSearchSurface())
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false).padding(.leading, 16)
        .frame(width: max(0, width), height: kind == .person ? 120 : 136, alignment: .leading)
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func block(_ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(fill).frame(height: height)
    }
}
