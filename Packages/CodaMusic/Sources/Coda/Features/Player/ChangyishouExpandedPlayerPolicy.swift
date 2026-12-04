import Foundation

/// Independent Readcc composition. The reference metadata confirms cover=0 /
/// lyric=1, not this Swift source or the adaptive layout constants below.
enum ChangyishouPlayerPage: Int, Equatable {
    case cover = 0
    case lyrics = 1
}

enum ChangyishouPlayerPanel: Equatable {
    case queue, comments, playlist
}

/// One presentation state for phone portrait, phone landscape and tablet.
/// Opening a panel never silently changes the user's cover/lyric selection.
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

    mutating func reset() {
        page = .cover
        panel = nil
    }
}

/// Readcc compatibility defaults, NOT recovered original SwiftUI dimensions.
/// No device idiom branches: window geometry alone chooses the composition.
struct ChangyishouExpandedPlayerLayout {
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

    init(size: CGSize) {
        let width = size.width.isFinite ? max(0, size.width) : 0
        let height = size.height.isFinite ? max(0, size.height) : 0
        isSplit = width >= Self.splitMinimumWidth && width > height
        isCompact = height < Self.compactHeight
        inset = width < Self.smallWidth ? Self.smallInset : Self.regularInset
        contentWidth = max(0, width - inset * 2)
        footerWidth = min(Self.maximumFooterWidth, contentWidth)
        transportHeight = isCompact ? 56 : 76
    }
}
