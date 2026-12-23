import SwiftUI
import YingxiaFilmCore

/// Search hits identify a provider and work, never a resolved playback URL. Actual
/// lines and files remain in VideoDetailView's detail-backed episode panel below.
struct LocalFilmResourcesView: View {
    let options: [LocalFilmSourceOption]
    let selectedID: String?
    let width: CGFloat
    let selectResource: (String) -> Void
    var showsHeading = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var expanded = false
    @State private var quality: FilmResourceResolution = .all
    @State private var index = FilmResolutionIndex()
    @State private var indexedInputs: [FilmResolutionIndex.Input] = []

    private var inputs: [FilmResolutionIndex.Input] {
        options.map { .init(id: $0.id, sourceID: $0.site.id, video: $0.video) }
    }
    private var selected: LocalFilmSourceOption? {
        options.first { $0.id == selectedID } ?? options.first
    }
    private func filteredOptions(indexIsCurrent: Bool, ids: Set<String>) -> [LocalFilmSourceOption] {
        // Unknown/pending entries remain inspectable. Only a current category
        // index may filter them, and no branch calls a playback/select callback.
        var seen = Set<String>()
        return options.filter { (!indexIsCurrent || ids.contains($0.id)) && seen.insert($0.id).inserted }
    }

    var body: some View {
        let snapshot = inputs
        let indexIsCurrent = indexedInputs == snapshot
        let visibleIDs = index.visibleIDs(in: quality)
        let activeID = selected?.id
        let visibleOptions = filteredOptions(indexIsCurrent: indexIsCurrent, ids: visibleIDs)
        return VStack(alignment: .leading, spacing: 12) {
            if showsHeading {
                Text("播放资源").font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            if indexIsCurrent {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(index.available) { category in
                            let active = quality == category
                            Button { quality = category } label: {
                                HStack(spacing: 5) {
                                    if active { Image(systemName: "checkmark").accessibilityHidden(true) }
                                    Text(category.title)
                                    Text("\(index.count(in: category))").monospacedDigit()
                                }
                                .font(.subheadline.weight(active ? .semibold : .regular))
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .foregroundStyle(active ? (colorScheme == .dark ? Color.black : Color.white) : Color.primary)
                                .background(active ? Color.primary : Color.primary.opacity(0.07), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(category.title)，\(index.count(in: category)) 个资源，\(index.sourceCount(in: category)) 个来源")
                            .accessibilityAddTraits(active ? [.isSelected] : [])
                            .accessibilityIdentifier("detail.resourceQuality.\(category.rawValue)")
                        }
                    }
                }
                Text("\(quality.title) · \(index.count(in: quality)) 个资源 · \(index.sourceCount(in: quality)) 个来源")
                    .font(.caption).foregroundStyle(.secondary)
                if let selectedID, quality != .all, !index.visibleIDs(in: quality).contains(selectedID) {
                    Text("当前所选资源不在此画质分组；筛选不会切换播放来源。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(visibleOptions) { option in
                        let active = option.id == activeID
                        Button {
                            expanded = false
                            selectResource(option.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    Text(option.resourceTitle).font(.headline).lineLimit(2)
                                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                }
                                HStack(spacing: 8) {
                                    Text(option.label).lineLimit(1)
                                    Spacer(minLength: 4)
                                    if indexIsCurrent, let categories = index.categoriesByResource[option.id] {
                                        Text(categories.map(\.title).joined(separator: " / ")).lineLimit(1)
                                    }
                                }.font(.caption).foregroundStyle(.secondary)
                                if let text = option.resourceDetail {
                                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            .frame(width: min(236, max(156, width * 0.52)), alignment: .leading)
                            .frame(minHeight: 92, alignment: .topLeading)
                            .padding(.horizontal, 12).padding(.vertical, 10)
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
                }.scrollTargetLayout().padding(.vertical, 2)
            }.scrollTargetBehavior(.viewAligned)
            if let selected {
                Button { expanded.toggle() } label: {
                    Label(expanded ? "收起媒体信息" : "展开媒体信息",
                          systemImage: expanded ? "chevron.up.circle" : "chevron.down.circle")
                        .font(.subheadline).frame(minHeight: 44)
                }
                .buttonStyle(.plain).accessibilityIdentifier("detail.source.mediaInfo")
                if expanded {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        Text("画质来自来源标注，未实测视频尺寸。线路与文件以站点详情为准。")
                        Text("来源：\(selected.label)")
                        if let text = selected.resourceDetail { Text(text) }
                        Text("线路与文件信息以下方站点详情实际返回为准。")
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: snapshot) {
            let requested = snapshot
            let work = Task.detached(priority: .utility) { FilmResolutionIndex.build(requested) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled, requested == inputs else { return }
            index = result
            indexedInputs = requested
            if !result.available.contains(quality) { quality = .all }
        }
        .padding(.top, 16)
        .accessibilityIdentifier("detail.sources")
    }
}
