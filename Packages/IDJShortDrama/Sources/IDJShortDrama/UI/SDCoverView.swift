// SPDX-License-Identifier: GPL-3.0-only
// Original Readcc authorized raster-cover UI. No independent image networking.
import SwiftUI
import UIKit
import ImageIO

private struct SDCoverRequest: Hashable {
    let item: SDItem
    let revision: Int
}

@MainActor
struct SDCoverView: View {
    @ObservedObject var store: SDStore
    let item: SDItem
    let maxPixel: Int
    @State private var image: UIImage?

    private var request: SDCoverRequest { SDCoverRequest(item: item, revision: store.authorizationRevision) }
    private var authorizedSelection: Bool {
        store.selectedSourceID == item.sourceID && store.sources.contains { $0.id == item.sourceID && $0.enabled }
    }

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else {
                Image(systemName: "film").font(.title).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .clipped().accessibilityHidden(true)
        .task(id: request) { await load(request) }
        .onChange(of: store.authorizationRevision) { _, _ in image = nil }
        .onChange(of: authorizedSelection) { _, allowed in if !allowed { image = nil } }
    }

    private func load(_ expected: SDCoverRequest) async {
        guard !Task.isCancelled, request == expected else { return }
        image = nil
        guard authorizedSelection, !item.cover.isEmpty else { return }
        do {
            let data = try await store.coverData(for: item)
            try Task.checkCancellation()
            guard request == expected, authorizedSelection, data.count <= 6 * 1_048_576 else { return }
            let limit = min(max(maxPixel, 64), 512)
            let worker = Task.detached(priority: .utility) { try Self.thumbnail(data, maxPixel: limit) }
            let cgImage = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            try Task.checkCancellation()
            guard request == expected, authorizedSelection else { return }
            if let cgImage { image = UIImage(cgImage: cgImage) }
        } catch {
            // Missing/unsupported/encrypted/failed raster covers use the placeholder only.
            guard !Task.isCancelled, request == expected else { return }
            image = nil
        }
    }

    nonisolated private static func thumbnail(_ data: Data, maxPixel: Int) throws -> CGImage? {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0, width <= 200_000, height <= 200_000, width * height <= 200_000_000 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false
        ]
        let result = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        try Task.checkCancellation()
        return result
    }
}
