import Foundation

/// The screenshots supplied on 2026-12-04 bind cover=0 / lyrics=1.
enum ChangyishouPlayerPage: Int, Equatable {
    case cover = 0
    case lyrics = 1
}

enum ChangyishouPlayerPanel: String, Equatable, Identifiable {
    case queue, comments, playlist
    var id: String { rawValue }
}

struct ChangyishouExpandedPlayerState: Equatable {
    private(set) var page: ChangyishouPlayerPage = .cover
    private(set) var panel: ChangyishouPlayerPanel?

    mutating func setLyrics(_ shown: Bool) {
        page = shown ? .lyrics : .cover
        panel = nil
    }
    mutating func togglePanel(_ requested: ChangyishouPlayerPanel) {
        panel = panel == requested ? nil : requested
    }
    mutating func closePanel() { panel = nil }
    mutating func reset() { page = .cover; panel = nil }
}

/// Measured from the user's COVER/LYRICS references, not the earlier Readcc
/// screenshot. Coordinates include the status/home safe areas at 430 x 932.
/// The OS draws those bars; they are never imitated inside the player.
struct ChangyishouExpandedPlayerLayout {
    static let referenceWidth: CGFloat = 430
    static let referenceHeight: CGFloat = 932
    static let referenceArtworkTop: CGFloat = 160
    static let referenceArtworkSide: CGFloat = 232
    static let referenceTitleY: CGFloat = 429
    static let referenceArtistY: CGFloat = 473
    static let referenceBadgesY: CGFloat = 514
    static let referencePreviewY: CGFloat = 592
    static let referencePreviewHeight: CGFloat = 96
    static let referenceLyricsTop: CGFloat = 126
    static let referenceLyricsBottom: CGFloat = 638
    static let referenceProgressY: CGFloat = 655
    static let referenceTimeY: CGFloat = 683
    static let referenceTransportY: CGFloat = 755
    static let referenceUtilityY: CGFloat = 842
    static let referenceTransportSide: CGFloat = 60
    static let referencePlaySide: CGFloat = 90
    static let referenceUtilitySide: CGFloat = 44
    static let referenceSeekThumb: CGFloat = 18
    static let referenceHorizontalInset: CGFloat = 28
    static let referenceUtilitySpacing: CGFloat = 20
    static let referenceTransportCenters: [CGFloat] = [42, 121, 215, 309, 388]

    // Compatibility geometry remains available to existing model callers.
    static let splitMinimumWidth: CGFloat = 700
    static let compactHeight: CGFloat = 500
    static let regularInset: CGFloat = 24
    static let smallInset: CGFloat = 16
    static let smallWidth: CGFloat = 350
    static let maximumFooterWidth: CGFloat = 600
    let isSplit: Bool
    let isCompact: Bool
    let inset: CGFloat
    let contentWidth: CGFloat
    let footerWidth: CGFloat
    let transportHeight: CGFloat

    let scale: CGFloat
    let canvasOrigin: CGPoint
    let canvasSize: CGSize
    let viewportSize: CGSize

    init(size: CGSize) {
        let width = size.width.isFinite ? max(0, size.width) : 0
        let height = size.height.isFinite ? max(0, size.height) : 0
        isSplit = width >= Self.splitMinimumWidth && width > height
        isCompact = height < Self.compactHeight
        inset = width < Self.smallWidth ? Self.smallInset : Self.regularInset
        contentWidth = max(0, width - inset * 2)
        footerWidth = min(Self.maximumFooterWidth, contentWidth)
        transportHeight = isCompact ? 56 : 76
        scale = max(0, min(width / Self.referenceWidth, height / Self.referenceHeight))
        canvasSize = CGSize(width: Self.referenceWidth * scale, height: Self.referenceHeight * scale)
        canvasOrigin = CGPoint(x: (width - canvasSize.width) / 2, y: (height - canvasSize.height) / 2)
        viewportSize = CGSize(width: width, height: height)
    }

    func x(_ value: CGFloat) -> CGFloat { canvasOrigin.x + value * scale }
    func y(_ value: CGFloat) -> CGFloat { canvasOrigin.y + value * scale }
    func length(_ value: CGFloat) -> CGFloat { value * scale }
}
