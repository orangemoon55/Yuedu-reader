import SwiftUI
import UIKit
// Shared original image loader from STV/Manga/MangaViews.swift; no manga role.
struct MangaPageImage: View {
    let url: String
    var headers: [String: String] = [:]
    var onTap: (() -> Void)? = nil
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                if let onTap {
                    Button(action: onTap) {
                        Image(uiImage: image).resizable().aspectRatio(image.size, contentMode: .fit)
                    }
                    .buttonStyle(PressScale(scale: 0.99))
                    .accessibilityLabel("查看大图")
                } else {
                    Image(uiImage: image).resizable().aspectRatio(image.size, contentMode: .fit)
                }
            } else if failed {
                Button { failed = false; Task { await load() } } label: { Label("加载失败，点我重试", systemImage: "arrow.clockwise").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7)) }
                    .buttonStyle(PressScale())
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else { DSSpinner(size: 26, tint: .white.opacity(0.8)).frame(maxWidth: .infinity, minHeight: 420) }
        }
        .task(id: url) { await load() }
    }
    private func load() async {
        do { image = try await CoverStore.shared.image(url: url, headers: headers, maxWidth: 1800) } catch { failed = true }
    }
}
