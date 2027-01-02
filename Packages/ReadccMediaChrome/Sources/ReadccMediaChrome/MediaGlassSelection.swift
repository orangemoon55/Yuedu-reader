import SwiftUI
import UIKit

/// Selected tint uses the same contrast-normalized accent as the reading module's
/// floating navigation capsule. Values are opaque so the selected label remains legible.
public enum MediaGlassSelectionTint {
    public static func resolve(tint: Color, scheme: ColorScheme,
                               contrast: ColorSchemeContrast) -> Color {
        let dark = scheme == .dark
        let increased = contrast == .increased
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: dark ? .dark : .light),
            UITraitCollection(accessibilityContrast: increased ? .high : .normal)
        ])
        let blue = UIColor.systemBlue.resolvedColor(with: traits)
        let accent = UIColor(tint).resolvedColor(with: traits)
        var br: CGFloat = 0, bg: CGFloat = 0.48, bb: CGFloat = 1, ba: CGFloat = 1
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        _ = blue.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        if !accent.getRed(&ar, green: &ag, blue: &ab, alpha: &aa) {
            ar = br; ag = bg; ab = bb; aa = 1
        }
        aa = min(1, max(0, aa))
        ar = br * (1 - aa) + min(1, max(0, ar)) * aa
        ag = bg * (1 - aa) + min(1, max(0, ag)) * aa
        ab = bb * (1 - aa) + min(1, max(0, ab)) * aa
        let peak = max(ar, max(ag, ab))
        if peak - min(ar, min(ag, ab)) <= peak * 0.12 {
            ar = br; ag = bg; ab = bb
        }
        let high = max(ar, max(ag, ab)), low = min(ar, min(ag, ab))
        let isBlueAccent = ab > ag && ag > ar && ab - ar > 0.15
        let saturation = min(dark && isBlueAccent ? 0.90 : 0.80,
                             max(0.55, high > 0 ? (high - low) / high : 0.55))
        let amount: CGFloat = dark ? 1 : (increased ? 0.38 : 0.28)
        func channel(_ value: CGFloat) -> CGFloat {
            var position = high > low ? (value - low) / (high - low) : 0
            if dark && isBlueAccent && value == ag { position = min(0.52, position) }
            return 1 - saturation * (1 - position) * amount
        }
        let r = channel(ar), g = channel(ag), b = channel(ab)
        func luminance(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGFloat {
            func linear(_ value: CGFloat) -> CGFloat {
                value <= 0.04045 ? value / 12.92 : CGFloat(pow(Double((value + 0.055) / 1.055), 2.4))
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
        let lower: CGFloat = dark ? (increased ? 0.075 : 0.14) : (increased ? 0.48 : 0.58)
        let upper: CGFloat = dark ? (increased ? 0.095 : 0.17) : (increased ? 0.70 : 0.80)
        let current = luminance(r, g, b)
        let target = min(upper, max(lower, current))
        var adjustment: CGFloat = 0
        let endpoint: CGFloat = current < lower ? 1 : 0
        if current != target {
            var low: CGFloat = 0, high: CGFloat = 1
            for _ in 0..<20 {
                let middle = (low + high) / 2
                let value = luminance(r + (endpoint - r) * middle,
                                      g + (endpoint - g) * middle,
                                      b + (endpoint - b) * middle)
                if (value < target) == (endpoint == 1) { low = middle } else { high = middle }
            }
            adjustment = high
        }
        return Color(uiColor: UIColor(
            red: r + (endpoint - r) * adjustment,
            green: g + (endpoint - g) * adjustment,
            blue: b + (endpoint - b) * adjustment,
            alpha: 1
        ))
    }
}

/// Neutral selection on one continuous material. Do not sample the cover a
/// second time or paint the host feature's brand colour behind a single tab.
public struct MediaGlassSelectionSurface<SelectionShape: Shape>: View {
    private let shape: SelectionShape
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    // Preserve the public call site for existing hosts.
    public init(shape: SelectionShape, tint _: Color) {
        self.shape = shape
    }

    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        // Light captures measure ~224 inside the pill against ~243 outside it.
        // The wash follows the live background, including warm poster colours.
        shape.fill(Color.primary.opacity(scheme == .dark ? 0.15 : 0.08))
            .overlay {
                if contrast == .increased || differentiate {
                    shape.stroke(Color.primary.opacity(0.85), lineWidth: 2)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
