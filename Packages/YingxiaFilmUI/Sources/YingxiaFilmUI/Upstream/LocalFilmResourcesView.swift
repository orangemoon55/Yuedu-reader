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
    @State private var expanded = false
    @State private var index = FilmResolutionIndex()
    @State private var indexedInputs: [FilmResolutionIndex.Input] = []

    private var inputs: [FilmResolutionIndex.Input] {
        options.map { .init(id: $0.id, sourceID: $0.site.id, video: $0.video) }
    }
    private var selected: LocalFilmSourceOption? {
        options.first { $0.id == selectedID } ?? options.first
    }
    // One pill per real, source-scoped hit, regardless of annotation availability.
    private var visibleOptions: [LocalFilmSourceOption] {
        var seen = Set<String>()
        return options.filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        let snapshot = inputs
        let indexIsCurrent = indexedInputs == snapshot
        let activeID = selected?.id
        return VStack(alignment: .leading, spacing: 12) {
            if showsHeading {
                Text("播放资源").font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(visibleOptions) { option in
                        let active = option.id == activeID
                        Button {
                            expanded = false
                            selectResource(option.id)
                        } label: {
                            HStack(spacing: 6) {
                                if active { Image(systemName: "checkmark").accessibilityHidden(true) }
                                Text(option.label).fontWeight(.semibold).layoutPriority(2)
                                Text(option.resourceTitle).foregroundStyle(.secondary).truncationMode(.middle)
                                let categories = (index.categoriesByResource[option.id] ?? []).filter { $0 != .unconfirmed && $0 != .all }
                                if indexIsCurrent, !categories.isEmpty {
                                    Text(categories.map(\.title).joined(separator: " / ")).font(.caption2)
                                        .foregroundStyle(.secondary).layoutPriority(1)
                                }
                            }
                            .font(.footnote).lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .frame(minWidth: 96, idealWidth: nil, maxWidth: min(320, max(176, width - 40)), minHeight: 32)
                            .background(Color.primary.opacity(active ? 0.13 : 0.055), in: Capsule())
                            .overlay { Capsule().strokeBorder(Color.primary.opacity(active ? 0.32 : 0.09), lineWidth: 1) }
                            .frame(minHeight: 44).contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityHint(Text(option.resourceDetail ?? ""))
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
        }
        .padding(.top, 16)
        .accessibilityIdentifier("detail.sources")
    }
}
