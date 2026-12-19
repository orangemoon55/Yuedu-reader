import SwiftUI

/// Search hits identify a provider and work, never a resolved playback URL. Actual
/// lines and files remain in VideoDetailView's detail-backed episode panel below.
struct LocalFilmResourcesView: View {
    let options: [LocalFilmSourceOption]
    let sites: [LocalFilmSiteOption]
    let selectedID: String?
    let width: CGFloat
    let selectResource: (String) -> Void
    let selectSite: ((String) -> Void)?
    @State private var expanded = false

    private var selected: LocalFilmSourceOption? {
        options.first { $0.id == selectedID } ?? options.first
    }
    private var visibleOptions: [LocalFilmSourceOption] {
        guard let siteID = selected?.site.id else { return [] }
        return options.filter { $0.site.id == siteID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("播放资源").font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sites) { site in
                        let active = selected?.site.id == site.id
                        Button {
                            expanded = false
                            if let selectSite { selectSite(site.id) }
                            else if let first = options.first(where: { $0.site.id == site.id }) { selectResource(first.id) }
                        } label: {
                            Text("\(site.name) \(site.count)")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(Color.primary.opacity(active ? 0.13 : 0.055), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(site.name)，\(site.count) 个搜索资源")
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                        .accessibilityIdentifier("detail.sourceSite.\(site.id)")
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(visibleOptions) { option in
                        let active = option.id == selected?.id
                        Button {
                            expanded = false
                            selectResource(option.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    Text(option.resourceTitle).font(.headline).lineLimit(2)
                                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                }
                                Text(option.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                if let text = option.resourceDetail {
                                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            .frame(width: min(max(width - 76, 210), 320), alignment: .leading)
                            .padding(14)
                            .background(Color.primary.opacity(active ? 0.10 : 0.045), in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(Color.primary.opacity(active ? 0.28 : 0.08), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                        .accessibilityIdentifier("detail.source.\(option.id)")
                    }
                }
            }
            Text("选择资源后读取该站点的实际线路和文件；搜索命中不代表已验证可播放。")
                .font(.caption).foregroundStyle(.secondary)
            if let selected {
                Button { expanded.toggle() } label: {
                    Label(expanded ? "收起媒体信息" : "展开媒体信息",
                          systemImage: expanded ? "chevron.up.circle" : "chevron.down.circle")
                        .font(.subheadline).frame(minHeight: 44)
                }
                .buttonStyle(.plain).accessibilityIdentifier("detail.source.mediaInfo")
                if expanded {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("来源：\(selected.label)")
                        if let text = selected.resourceDetail { Text(text) }
                        Text("线路与文件信息以下方站点详情实际返回为准。")
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 16)
        .accessibilityIdentifier("detail.sources")
    }
}
