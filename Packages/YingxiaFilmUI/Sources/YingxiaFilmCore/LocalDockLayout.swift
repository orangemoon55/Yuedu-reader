import Foundation

/// Layout values shared by the floating media bar and accessories whose container
/// may extend beyond the bar's safe area (HTML) or start inside a navigation stack.
public enum LocalDockLayout {
    public static let horizontalPadding: CGFloat = 12
    public static let musicHeight: CGFloat = 56
    public static let musicSpacing: CGFloat = 8

    /// Reading-style capsule (72pt touch row + 4pt top gap), and its optional music strip.
    public static func inset(showsMusic: Bool) -> CGFloat {
        76 + (showsMusic ? musicHeight + musicSpacing : 0)
    }

    public static func accessoryBottom(containerBottom: CGFloat, safeAreaBottom: CGFloat,
                                       dockTop: CGFloat?, fallbackInset: CGFloat, gap: CGFloat = 12) -> CGFloat {
        if let dockTop, dockTop.isFinite, containerBottom.isFinite {
            return max(gap, containerBottom - dockTop + gap)
        }
        return max(0, safeAreaBottom) + max(0, fallbackInset) + gap
    }
}
