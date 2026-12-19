#if os(iOS)
import SwiftUI
import UIKit

/// Film-style 44pt progress target, with preview-only dragging and one commit on release.
/// Host owns time, valid seek bounds, accessibility text, and every actual transport command.
public struct MediaSeekTrack: View {
    public let value: Double
    public let bounds: ClosedRange<Double>
    public let buffered: Double?
    public let tint: Color
    public let resetID: String
    private let onScrub: (Double?) -> Void
    private let onCommit: (Double) -> Void
    private let onIncrement: (() -> Void)?
    private let onDecrement: (() -> Void)?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = MediaSeekDraft()

    public init(value: Double, bounds: ClosedRange<Double>, buffered: Double? = nil,
                tint: Color = .white, resetID: String = "",
                onScrub: @escaping (Double?) -> Void, onCommit: @escaping (Double) -> Void,
                onIncrement: (() -> Void)? = nil, onDecrement: (() -> Void)? = nil) {
        self.value = value; self.bounds = bounds; self.buffered = buffered
        self.tint = tint; self.resetID = resetID
        self.onScrub = onScrub; self.onCommit = onCommit
        self.onIncrement = onIncrement; self.onDecrement = onDecrement
    }

    private var acceptsInput: Bool { isEnabled && scenePhase == .active && MediaSeekPolicy.valid(bounds) }
    private var held: Bool { draft.position != nil }

    public var body: some View {
        GeometryReader { viewport in
            let width = Double(viewport.size.width)
            let shown = draft.position ?? MediaSeekPolicy.clamp(value, in: bounds) ?? bounds.lowerBound
            let fraction = progress(shown)
            let x = CGFloat(fraction) * max(0, viewport.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.2)).frame(height: held ? 6 : 4)
                if let buffered, buffered.isFinite {
                    Capsule().fill(tint.opacity(0.4))
                        .frame(width: max(0, viewport.size.width * CGFloat(progress(buffered))), height: held ? 6 : 4)
                }
                Capsule().fill(tint).frame(width: max(0, x), height: held ? 6 : 4)
                Circle().fill(tint).frame(width: held ? 24 : 14, height: held ? 24 : 14)
                    .shadow(color: .black.opacity(0.35), radius: 3)
                    .offset(x: x - (held ? 12 : 7))
            }
            .frame(width: viewport.size.width, height: CGFloat(MediaSeekPolicy.trackHitHeight))
            .contentShape(Rectangle())
            .overlay {
                MediaSeekTrackGestures(enabled: acceptsInput, resetID: resetID, changed: { gesture in
                    changed(gesture, width: width)
                }, ended: { gesture in
                    guard draft.position != nil else { return }
                    guard let gesture, acceptsInput else { cancel(); return }
                    changed(gesture, width: width)
                    let target = draft.position
                    draft = MediaSeekDraft()
                    if let target { onCommit(target) }
                    else { onScrub(nil) }
                }, tapped: { point in
                    guard acceptsInput, draft.position == nil,
                          let target = MediaSeekPolicy.trackPosition(x: Double(point.x), width: width, bounds: bounds) else { return }
                    onCommit(target)
                })
                .accessibilityHidden(true)
            }
        }
        .frame(height: CGFloat(MediaSeekPolicy.trackHitHeight))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isAdjustable)
        .accessibilityAdjustableAction { direction in
            guard acceptsInput else { return }
            if direction == .increment { onIncrement?() }
            else if direction == .decrement { onDecrement?() }
        }
        .onChange(of: isEnabled) { _, value in if !value { cancel() } }
        .onChange(of: scenePhase) { _, value in if value != .active { cancel() } }
        .onChange(of: resetID) { _, _ in cancel() }
        .onChange(of: bounds) { _, _ in cancel() }
        .onDisappear { cancel() }
    }

    private func progress(_ seconds: Double) -> Double {
        guard let clamped = MediaSeekPolicy.clamp(seconds, in: bounds) else { return 0 }
        return (clamped - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
    }

    private func changed(_ gesture: MediaSeekTrackGestures.Value, width: Double) {
        guard acceptsInput else { cancel(); return }
        let previousFineness = draft.fineness
        if let target = draft.change(startX: Double(gesture.startLocation.x), startY: Double(gesture.startLocation.y),
            x: Double(gesture.location.x), y: Double(gesture.location.y), width: width, value: value, bounds: bounds) {
            onScrub(target)
            if previousFineness != draft.fineness { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    private func cancel() {
        guard draft.position != nil else { return }
        draft = MediaSeekDraft()
        onScrub(nil)
    }
}
#endif
