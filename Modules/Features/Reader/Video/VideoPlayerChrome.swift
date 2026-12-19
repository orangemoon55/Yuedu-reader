import SwiftUI

/// Visual-only HUD; VoiceOver uses the native brightness/volume system controls instead.
struct VideoLevelBadge: View {
    let kind: VideoPanKind
    let value: Double

    var body: some View {
        HStack(spacing: DSSpacing.sm) {
            Image(systemName: kind == .brightness ? "sun.max.fill" :
                    (value <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                .accessibilityHidden(true)
            ProgressView(value: VideoGestureMath.clampLevel(value))
                .tint(DSColor.textOnFixedFill)
                .frame(width: DSLayout.videoLevelIndicatorWidth)
            Text(VideoGestureMath.clampLevel(value), format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
        }
        .font(DSFont.subheadline)
        .foregroundStyle(DSColor.textOnFixedFill)
        .padding(.horizontal, DSSpacing.lg)
        .padding(.vertical, DSSpacing.sm)
        .background(DSColor.videoControlScrim, in: Capsule())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Picture levels") {
    ZStack {
        DSColor.videoPlayerBackground.ignoresSafeArea()
        VideoLevelBadge(kind: .brightness, value: 0.65)
    }
}
