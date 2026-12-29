import SwiftUI
import Perception
import CoreImage
import ImageIO
import YingxiaFilmCore

/// A bounded, off-main-thread paint pass. The bottom of a cover gradually loses detail and
/// merges into its own colour, so the full-screen background and the scrolling shelves join.
struct DiscoverPaint: @unchecked Sendable {
    let image: CGImage
    let red: Double
    let green: Double
    let blue: Double
    var color: Color { Color(red: red, green: green, blue: blue) }
    var isDark: Bool { red * 0.2126 + green * 0.7152 + blue * 0.0722 < 0.58 }
}

/// Only promote ordinary, unsigned TMDB portraits to the supported w780
/// rendition. Keep mirrors, signed URLs and the configured original untouched.
enum DiscoverPosterSize {
    static func preferred(_ url: URL) -> URL {
        guard url.scheme == "https", ["image.tmdb.org", "images.tmdb.org"].contains(url.host?.lowercased() ?? ""),
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard path.count == 5, path[1] == "t", path[2] == "p", !path[4].isEmpty,
              ["w92", "w154", "w185", "w342", "w500"].contains(String(path[3])) else { return url }
        parts.percentEncodedPath = "/t/p/w780/" + path[4]
        return parts.url ?? url
    }
}

private struct DiscoverPosterSession: Equatable, Sendable {
    let identity: String
    let original: Bool
    let revision: UInt64

    init(_ settings: TMDBServiceSettings) {
        identity = settings.serviceIdentity
        original = settings.enabled && settings.ultraHD
        revision = MediaCache.shared.revision
    }

    var current: Bool { self == DiscoverPosterSession(.load()) }
}

actor DiscoverPainter {
    static let shared = DiscoverPainter()
    private var cache: [String: DiscoverPaint] = [:]
    private var order: [String] = []
    private struct Pending {
        let id: UUID
        let task: Task<DiscoverPaint?, Never>
        var waiters: Set<UUID>
    }
    private var pending: [String: Pending] = [:]
    #if os(iOS)
    private let maxPixels = 1152
    #else
    private let maxPixels = 1600
    #endif

    /// The home pager and the detail header share one rendition and one decode.
    /// Smaller cards and soft backgrounds retain their previous resolution.
    func poster(_ source: URL) async -> DiscoverPaint? {
        #if os(iOS)
        guard !Task.isCancelled else { return nil }
        let settings = TMDBServiceSettings.load()
        let session = DiscoverPosterSession(settings)
        let configured = TMDBServiceSettings.artworkURL(source, settings: settings)
        let preferred = DiscoverPosterSize.preferred(configured)
        if let paint = await request(PosterResource(url: preferred), soft: false, session: session) {
            return paint
        }
        guard preferred != configured, !Task.isCancelled, session.current else { return nil }
        return await request(PosterResource(url: configured), soft: false, session: session)
        #else
        return await paint(source)
        #endif
    }

    /// `headers` for a source's poster; `soft` blurs the whole cover, for a poster standing in for a backdrop (Watch Now's
    /// Up Next), whose sharp half would show its low resolution at the size of the screen.
    func paint(_ source: URL, headers: [String: String] = [:], soft: Bool = false) async -> DiscoverPaint? {
        guard !Task.isCancelled else { return nil }
        let resource = PosterResource(url: TMDBServiceSettings.artworkURL(source), headers: headers)
        return await request(resource, soft: soft, session: nil)
    }

    private func request(_ resource: PosterResource, soft: Bool, session: DiscoverPosterSession?) async -> DiscoverPaint? {
        let key = (session.map { "hd|\($0.identity)|\($0.revision)|" } ?? (soft ? "soft|" : "")) + resource.cacheKey
        if let cached = cache[key] {
            order.removeAll { $0 == key }; order.append(key)
            return cached
        }
        let waiter = UUID()
        let request: Pending
        if var existing = pending[key] {
            existing.waiters.insert(waiter)
            request = existing
        } else {
            let limit = session == nil ? maxPixels : 1920
            // Keep cache hits, cancellation and new waiters independent of disk and GPU work.
            let task = Task.detached(priority: Task.currentPriority) {
                await Self.render(resource, soft: soft, maxPixels: limit, session: session)
            }
            request = Pending(id: UUID(), task: task, waiters: [waiter])
        }
        pending[key] = request
        let result = await withTaskCancellationHandler {
            await request.task.value
        } onCancel: {
            Task { await self.cancel(key, id: request.id, waiter: waiter) }
        }
        let valid = session?.current != false
        if pending[key]?.id == request.id {
            pending[key] = nil
            if let result, valid, !request.task.isCancelled {
                cache[key] = result
                order.append(key)
                var bytes = cache.values.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
                while order.count > 3 || bytes > 32 * 1024 * 1024 {
                    if let evicted = cache.removeValue(forKey: order.removeFirst()) {
                        bytes -= evicted.image.bytesPerRow * evicted.image.height
                    }
                }
            }
        }
        return Task.isCancelled || !valid ? nil : result
    }

    private func cancel(_ key: String, id: UUID, waiter: UUID) {
        guard var request = pending[key], request.id == id else { return }
        request.waiters.remove(waiter)
        if request.waiters.isEmpty {
            pending[key] = nil
            request.task.cancel()
        } else {
            pending[key] = request
        }
    }

    private static func render(_ resource: PosterResource, soft: Bool, maxPixels: Int,
                               session: DiscoverPosterSession?) async -> DiscoverPaint? {
        guard !Task.isCancelled else { return nil }
        let renderer = DiscoverPaintRenderer.shared
        guard let session else {
            guard let data = try? await TMDBServiceSettings.artworkData(for: resource.url, headers: resource.headers),
                  !Task.isCancelled else { return nil }
            return await renderer.decode(data, soft: soft, maxPixels: maxPixels)
        }
        // A ticket predating a purge can never repopulate the cache. Persist only
        // validated, compressed bytes; a corrupt hit falls through to a fresh request.
        let disk = MediaCache.shared
        let ticket = disk.ticket()
        let scope = PosterResource.artworkScope(resource.url)
        let key = "poster|" + session.identity + "|" + resource.cacheKey
        guard session.current else { return nil }
        if let data = disk.data(for: key, kind: .artwork, scope: scope), !Task.isCancelled,
           let cached = await renderer.decode(data, soft: soft, maxPixels: maxPixels) {
            return cached
        }
        guard !Task.isCancelled, session.current,
              let data = try? await TMDBServiceSettings.artworkData(for: resource.url, headers: resource.headers),
              !Task.isCancelled, session.current,
              let paint = await renderer.decode(data, soft: soft, maxPixels: maxPixels),
              !Task.isCancelled, session.current else { return nil }
        disk.store(data, for: key, kind: .artwork, scope: scope, ttl: 30 * 86400, ticket: ticket)
        return paint
    }
}

/// Serialize full-resolution ImageIO/Core Image passes to bound transient memory.
private actor DiscoverPaintRenderer {
    static let shared = DiscoverPaintRenderer()
    private let context = CIContext(options: [.cacheIntermediates: false])

    func decode(_ data: Data, soft: Bool, maxPixels: Int) -> DiscoverPaint? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool { makePaint(data, soft: soft, maxPixels: maxPixels) }
    }

    private func makePaint(_ data: Data, soft: Bool, maxPixels: Int) -> DiscoverPaint? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary), decoded.width > 0, decoded.height > 0, !Task.isCancelled else { return nil }
        let rgb = palette(decoded)
        let output = composite(decoded, rgb: rgb, soft: soft) ?? decoded
        guard !Task.isCancelled else { return nil }
        return DiscoverPaint(image: output, red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    // A failed filter/render must still leave the user with a usable cover.
    private func composite(_ decoded: CGImage, rgb: (Double, Double, Double), soft: Bool) -> CGImage? {
        let image = CIImage(cgImage: decoded)
        let rect = image.extent
        guard !rect.isEmpty, !rect.isInfinite, !Task.isCancelled,
              let blurred = CIFilter(name: "CIGaussianBlur", parameters: [
                kCIInputImageKey: image.clampedToExtent(), kCIInputRadiusKey: rect.width * (soft ? 0.09 : 0.055)
              ])?.outputImage?.cropped(to: rect) else { return nil }
        guard let mask = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: rect.height * 0.62),
            "inputPoint1": CIVector(x: 0, y: rect.height * 0.38),
            "inputColor0": CIColor.black, "inputColor1": CIColor.white,
        ])?.outputImage?.cropped(to: rect) else { return nil }
        let progressive: CIImage
        if soft {
            progressive = blurred
        } else {
            guard let blend = CIFilter(name: "CIBlendWithMask", parameters: [
                kCIInputImageKey: blurred, kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask
            ])?.outputImage else { return nil }
            progressive = blend
        }
        let tint = CIColor(red: rgb.0, green: rgb.1, blue: rgb.2)
        guard let fade = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: rect.height * 0.52),
            "inputPoint1": CIVector(x: 0, y: rect.height * 0.015),
            "inputColor0": CIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 0),
            "inputColor1": tint,
        ])?.outputImage?.cropped(to: rect) else { return nil }
        let composited = fade.composited(over: progressive)
        guard !Task.isCancelled else { return nil }
        return context.createCGImage(composited, from: rect)
    }

    private func palette(_ image: CGImage) -> (Double, Double, Double) {
        let width = 24, height = 36
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return (0.08, 0.08, 0.08)
        }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Let Core Graphics own the storage throughout the draw and sampling pass.
        defer { withExtendedLifetime(bitmap) {} }
        guard let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return (0.08, 0.08, 0.08) }
        struct Bin { var weight = 0.0; var r = 0.0; var g = 0.0; var b = 0.0 }
        var bins: [Int: Bin] = [:]
        // CGContext's first row is the image's bottom. Prefer the lower half; ignore printed
        // white credits and near-black letterboxing when choosing a surrounding surface.
        for y in 0..<22 {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
                let high = max(r, g, b), low = min(r, g, b)
                guard high > 0.055, low < 0.88 else { continue }
                let saturation = high > 0 ? (high - low) / high : 0
                let weight = (0.35 + saturation * 1.65) * (1 - Double(y) / 45)
                let key = Int(r * 5) * 36 + Int(g * 5) * 6 + Int(b * 5)
                var bin = bins[key, default: Bin()]
                bin.weight += weight; bin.r += r * weight; bin.g += g * weight; bin.b += b * weight
                bins[key] = bin
            }
        }
        guard let dominant = bins.values.max(by: { $0.weight < $1.weight }), dominant.weight > 0 else { return (0.08, 0.08, 0.08) }
        return (dominant.r / dominant.weight, dominant.g / dominant.weight, dominant.b / dominant.weight)
    }
}

/// Lives behind the scroll view. Only the cover responds to scroll; the sampled surface stays
/// screen-sized. The image is already progressively blurred, avoiding live full-screen blur passes.
struct DiscoverBackdrop: View {
    let paint: DiscoverPaint?
    let width: CGFloat
    let heroHeight: CGFloat
    let scrollY: CGFloat
    let trailer: TMDBMatch.Trailer?
    let playsTrailer: Bool
    var panX: CGFloat = 0
    @State private var videoReady = false
    /// Mac: the floating sidebar's width, which the split view reports as a leading inset.
    @State private var leadingInset: CGFloat = 0
    var body: some View {
        WithPerceptionTracking {
            #if os(tvOS)
            ZStack(alignment: .top) {
                Color(red: 0.018, green: 0.028, blue: 0.035)
                ZStack {
                    if let paint {
                        Image(decorative: paint.image, scale: 1).resizable().scaledToFill()
                            .frame(width: width, height: heroHeight).clipped()
                    }
                    if let trailer, playsTrailer {
                        DiscoverTrailer(trailer: trailer).frame(width: width, height: heroHeight).clipped()
                    }
                    LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Color(red: 0.018, green: 0.028, blue: 0.035), location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: width, height: heroHeight)
                .offset(y: -max(0, scrollY) * 0.6)
                .opacity(max(0, 1 - max(0, scrollY) / heroHeight))
            }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
            #else
            paintedBackdrop
            #if os(macOS)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.leading } action: { leadingInset = $0 }
            #endif
            .discoverFullBleed()
            .accessibilityHidden(true)
            .appOnChange(of: trailer) { _, _ in videoReady = false }
            .appOnChange(of: playsTrailer) { _, plays in if !plays { videoReady = false } }
            #endif
        }
    }
    #if !os(tvOS)
    private var paintedBackdrop: some View {
        ZStack(alignment: .top) {
            (paint?.color ?? Color(white: 0.06))
            if let paint {
                poster(paint)
            }
            if let trailer, playsTrailer {
                trailerLayer(trailer)
            }
        }
    }

    private func poster(_ paint: DiscoverPaint) -> some View {
        let fade: CGFloat = max(0, 1 - max(0, scrollY - heroHeight * 0.45) / (heroHeight * 0.55))
        return Image(decorative: paint.image, scale: 1).resizable().scaledToFill()
            .frame(width: width, height: heroHeight)
            .scaleEffect(1.2 + max(0, -scrollY) / max(heroHeight, 1), anchor: .center)
            .offset(x: panX, y: -scrollY * 0.78)
            .opacity(Double(fade))
            .opacity(videoReady ? 0 : 1)
            .frame(width: width, height: heroHeight, alignment: .top).clipped()
            .mask {
                WithPerceptionTracking {
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72),
                                           .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                }
            }
    }

    private func trailerLayer(_ trailer: TMDBMatch.Trailer) -> some View {
        let fade: CGFloat = max(0, 1 - max(0, scrollY) / (heroHeight * 0.35))
        // On the Mac the video runs on under the sidebar, mirrored there, while staying centred on the page
        // (the inset is 0 elsewhere). An overlay, so the wider video doesn't widen the page.
        return Color.clear.frame(width: width, height: heroHeight).overlay(alignment: .trailing) {
            WithPerceptionTracking {
                DiscoverTrailer(trailer: trailer, mirrorWidth: leadingInset) { ready in
                    withAnimation(.easeOut(duration: 0.4)) { videoReady = ready }
                }
                    .frame(width: width + leadingInset, height: heroHeight)
                    .clipped()
            }
        }
            .offset(y: -max(0, scrollY) * 0.78)
            .opacity(Double(fade))
            .allowsHitTesting(false)
    }
    #endif

}
