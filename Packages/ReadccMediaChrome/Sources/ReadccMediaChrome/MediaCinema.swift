import Foundation

/// Value-only adapter of YingxiaFilmCore.SpeedBoost. A hold never writes the regular speed.
public struct MediaHoldSpeed: Equatable, Sendable {
    public static let rates: [Double] = [0.5, 1, 1.5, 2, 2.5, 3, 4]
    public static let standard = 2.0
    public static let step = 50.0
    public static let lockDistance = 80.0
    private let start: Int
    public private(set) var rate: Double
    public private(set) var locked = false

    public init(rate: Double = 2) {
        let wanted = rate.isFinite ? rate : Self.standard
        let index = Self.rates.indices.min { abs(Self.rates[$0] - wanted) < abs(Self.rates[$1] - wanted) } ?? 3
        start = index
        self.rate = Self.rates[index]
    }

    public mutating func moved(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        if y >= Self.lockDistance { locked = true }
        let span = Double(Self.rates.count)
        let steps = Int(min(span, max(-span, x / Self.step)).rounded(.towardZero))
        rate = Self.rates[min(max(0, start + steps), Self.rates.count - 1)]
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// Film mobile toolbar tokens. Players own their own session, menus and supported tracks.
public enum MediaCinema {
    public static let titleFont: Font = .headline
    public static let iconFont: Font = .title2.weight(.regular)
    public static let transportFont: Font = .title2.weight(.medium)
    public static let qualityFont: Font = .headline.weight(.bold)
    public static let actionFont: Font = .body.weight(.semibold)
    public static let timeFont: Font = .subheadline.weight(.bold).monospacedDigit()
    public static let target: CGFloat = 44
    public static let edge: CGFloat = 28
    public static let spacing: CGFloat = 8
    public static let section: CGFloat = 22
}
#endif
