import SwiftUI
import UIKit

/// Module-local controls consume the host preference without importing Readcc's app target.
/// Decoration never owns actions, hit regions, accessibility elements or scroll gestures.
private struct MediaGlassEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    public var readccMediaGlassEnabled: Bool {
        get { self[MediaGlassEnabledKey.self] }
        set { self[MediaGlassEnabledKey.self] = newValue }
    }
}

public struct MediaGlassPalette: Equatable {
    public let wash: Double
    public let selectedWash: Double
    public let sheen: Double
    public let shadow: Double

    public static func resolve(dark: Bool, increasedContrast: Bool) -> Self {
        Self(wash: dark ? 0.08 : 0.28,
             selectedWash: increasedContrast ? 1 : (dark ? 0.24 : 0.18),
             sheen: dark ? 0.035 : 0.10,
             shadow: dark ? 0.08 : 0.035)
    }
}

private struct LiveMediaBackdrop: UIViewRepresentable {
    let dark: Bool

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: effect)
        view.overrideUserInterfaceStyle = dark ? .dark : .light
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        guard view.overrideUserInterfaceStyle != style else { return }
        view.overrideUserInterfaceStyle = style
        view.effect = effect
    }

    private var effect: UIBlurEffect {
        UIBlurEffect(style: dark ? .systemMaterialDark : .systemMaterialLight)
    }
}

/// Tab-only material. One live backdrop per disconnected surface, with an
/// inside edge so the rim does not enlarge the measured 55pt silhouette.
struct MediaFloatingBarSurface<Surface: InsettableShape>: View {
    let shape: Surface
    @Environment(\.readccMediaGlassEnabled) private var enabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var opaque: Bool { !enabled || reduceTransparency || contrast == .increased }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        Group {
            if opaque {
                shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
            } else {
                LiveMediaBackdrop(dark: dark)
                    .overlay { shape.fill(Color(uiColor: .systemGray6).opacity(dark ? 0.18 : 0.12)) }
                    .clipShape(shape)
            }
        }
        .overlay {
            shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.40 : (dark ? 0.09 : 0.047)),
                               lineWidth: 1)
        }
        .shadow(color: .black.opacity(opaque ? 0 : (dark ? 0.21 : 0.11)), radius: 19, x: 0, y: 9)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The same public-API live material and optical palette as existing Readcc controls.
/// Supported systems deliberately share one renderer; this is not a fake snapshot blur.
public struct MediaGlassSurface<SurfaceShape: Shape>: View {
    private let shape: SurfaceShape
    private let selectedTint: Color?
    @Environment(\.readccMediaGlassEnabled) private var enabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    public init(shape: SurfaceShape, selectedTint: Color? = nil) {
        self.shape = shape
        self.selectedTint = selectedTint
    }

    private var palette: MediaGlassPalette {
        .resolve(dark: scheme == .dark, increasedContrast: contrast == .increased)
    }

    public var body: some View {
        Group {
            if !enabled || reduceTransparency || contrast == .increased {
                shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay {
                        if let selectedTint {
                            shape.fill(selectedTint.opacity(scheme == .dark ? 0.32 : 0.18))
                        }
                    }
            } else {
                LiveMediaBackdrop(dark: scheme == .dark)
                    .overlay {
                        shape.fill((scheme == .dark ? Color.black : .white).opacity(palette.wash))
                    }
                    .overlay {
                        if let selectedTint {
                            shape.fill(selectedTint.opacity(palette.selectedWash))
                        }
                    }
                    .overlay {
                        shape.fill(LinearGradient(
                            stops: [.init(color: .white.opacity(palette.sheen), location: 0),
                                    .init(color: .white.opacity(palette.sheen * 0.12), location: 0.43),
                                    .init(color: .clear, location: 0.58),
                                    .init(color: .white.opacity(palette.sheen * 0.32), location: 1)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(enabled && !reduceTransparency ? palette.shadow : 0),
                radius: 8, x: 0, y: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Background only: leaves upstream padding, frames, actions and accessibility untouched.
    public func readccMediaGlass(cornerRadius: CGFloat = 22, selected: Bool = false) -> some View {
        background {
            MediaGlassSurface(shape: RoundedRectangle(cornerRadius: max(0, cornerRadius), style: .continuous),
                              selectedTint: selected ? Color.accentColor : nil)
        }
    }
}

/// Optical press feedback, without scale/layout changes, custom gestures or replacement actions.
public struct MediaGlassPressStyle: ButtonStyle {
    public let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.readccMediaGlassEnabled) private var enabled

    public init(cornerRadius: CGFloat = 24) { self.cornerRadius = cornerRadius }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if enabled && !reduceTransparency {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(RadialGradient(colors: [.white.opacity(0.32), .white.opacity(0.05), .clear],
                                             center: .topLeading, startRadius: 0, endRadius: 110))
                        .opacity(configuration.isPressed ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .brightness(configuration.isPressed ? 0.035 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.12 : 0.22),
                       value: configuration.isPressed)
    }
}
