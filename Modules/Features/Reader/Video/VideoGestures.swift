import AVFoundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit
import ReadccMediaChrome

// MARK: - What a drag does

/// Film picture gestures: horizontal seeks; vertical uses the left/right half for levels.
enum VideoPanKind: Equatable, Sendable {
    case seek
    case brightness
    case volume

    init(start: CGPoint, translation: CGSize, in size: CGSize) {
        switch VideoGestureMath.panRegion(startX: Double(start.x), x: Double(translation.width),
                                          y: Double(translation.height), width: Double(size.width)) {
        case .seek: self = .seek
        case .brightness: self = .brightness
        case .volume: self = .volume
        }
    }
}

/// A drag in progress: what it does, the time or level it began from, and what it points at now.
struct VideoPan: Equatable {
    let kind: VideoPanKind
    let origin: Double
    var value: Double

    /// Seconds a quick swipe across jumps instead of scrubbing (Swiftfin's jump interval).
    static let jumpSeconds: Double = 10

    /// Match film: one picture-width swipe covers up to three minutes.
    static func secondsPerWidth(span: Double) -> Double {
        guard span.isFinite, span > 0 else { return 0 }
        return min(span, MediaSeekPolicy.pictureSpan)
    }

    /// The time a pan across points at, kept inside the seekable range. It moves from the origin
    /// brought into the range: a playlist without an end plays past its seekable window (measured:
    /// at 0:47 with 0–0:30 seekable), and a pan from outside it would otherwise stick at the edge.
    static func seekTime(origin: Double, translation: CGFloat, width: CGFloat, in range: ClosedRange<Double>) -> Double {
        MediaSeekPolicy.pictureTarget(start: origin, moved: Double(translation), width: Double(width), bounds: range)
            ?? MediaSeekPolicy.clamp(origin, in: range) ?? range.lowerBound
    }

    /// The level an edge pan sets: the picture's whole height spans the whole range, up raises.
    static func level(origin: Double, translation: CGFloat, height: CGFloat) -> Double {
        VideoGestureMath.level(origin: origin, translation: Double(translation), height: Double(height))
    }

    /// A short, quick swipe across: it jumps `jumpSeconds` rather than scrubbing.
    static func isFlick(translation: CGFloat, elapsed: TimeInterval) -> Bool {
        elapsed <= DSAnimation.videoFlickSeconds && abs(translation) >= DSLayout.videoSwipeThreshold
    }
}

// MARK: - Recognizers

/// The picture's gestures, through UIKit's recognizers: a long press reports when it begins and
/// when the finger lifts, and the recognizers keep one another apart — a pan does not start under a
/// held long press, and two fingers pinch instead of panning.
struct VideoGestureSurface: UIViewRepresentable {
    enum PanEvent {
        case began(start: CGPoint, translation: CGSize, size: CGSize)
        case changed(translation: CGSize, size: CGSize)
        case ended(translation: CGSize, size: CGSize, elapsed: TimeInterval)
        case cancelled
    }

    /// Only a tap while locked: it shows or hides the unlock button.
    let isLocked: Bool
    /// Disabling cancels in-flight gestures on backgrounding or while a sheet is presented.
    var isEnabled = true
    var resetID = 0
    let onTap: (CGPoint, CGSize) -> Void
    enum HoldEvent { case began, moved(CGSize), ended, cancelled }
    let onLongPress: (HoldEvent) -> Void
    let onPan: (PanEvent) -> Void
    /// The pinch's final scale.
    let onPinch: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        // VoiceOver reaches the controls instead; every gesture here has one.
        view.accessibilityElementsHidden = true
        let coordinator = context.coordinator
        coordinator.surface = self
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.numberOfTouchesRequired = 1
        let longPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.longPressed(_:)))
        longPress.minimumPressDuration = 0.35 // Film PictureGestures
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        longPress.numberOfTouchesRequired = 1
        longPress.allowableMovement = DSSpacing.sm
        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.pinched(_:)))
        // First recognized continuous gesture wins. Do not make a one-finger pan/hold
        // wait for a two-finger pinch to fail (that would defer it until finger-up).
        // UIKit's default prevention plus the delegate below makes these exclusive.
        tap.require(toFail: pan)
        tap.require(toFail: longPress)
        tap.require(toFail: pinch)
        for recognizer in [tap, longPress, pan, pinch] as [UIGestureRecognizer] {
            recognizer.delegate = coordinator
            view.addGestureRecognizer(recognizer)
        }
        coordinator.lockable = [longPress, pan, pinch]
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.surface = self
        if coordinator.resetID != resetID {
            coordinator.cancel()
            for recognizer in view.gestureRecognizers ?? [] { recognizer.isEnabled = false }
            coordinator.resetID = resetID
        }
        for recognizer in view.gestureRecognizers ?? [] {
            recognizer.isEnabled = isEnabled && (!isLocked || !coordinator.lockable.contains(recognizer))
        }
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.cancel()
        for recognizer in view.gestureRecognizers ?? [] { recognizer.isEnabled = false }
        coordinator.surface = nil
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var surface: VideoGestureSurface?
        var lockable: [UIGestureRecognizer] = []
        var resetID = 0
        private var panBegan: TimeInterval = 0
        private var isPanning = false
        private var isHolding = false
        private var holdStart = CGPoint.zero

        func cancel() {
            if isHolding { surface?.onLongPress(.cancelled) }
            if isPanning { surface?.onPan(.cancelled) }
            isHolding = false
            isPanning = false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            // This UIView is BELOW SwiftUI's chrome, never installed on its parent.
            // Keep an explicit guard as well if a UIKit control is later hosted here.
            var candidate = touch.view
            while let view = candidate {
                if view is UIControl { return false }
                candidate = view.superview
            }
            return gestureRecognizer.view != nil
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let velocity = pan.velocity(in: view)
            guard velocity.x.isFinite, velocity.y.isFinite else { return false }
            // Like Film: horizontal progress swipes use the whole exposed picture;
            // only vertical brightness/volume/episode starts avoid system top/bottom edges.
            if abs(velocity.x) > abs(velocity.y) { return true }
            return VideoGestureMath.acceptsStart(y: Double(pan.location(in: view).y),
                                                height: Double(view.bounds.height),
                                                inset: Double(DSLayout.minimumTapTarget))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            surface?.onTap(recognizer.location(in: view), view.bounds.size)
        }

        @objc func longPressed(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: recognizer.view)
            switch recognizer.state {
            case .began:
                holdStart = point
                isHolding = true
                surface?.onLongPress(.began)
            case .changed:
                guard isHolding else { return }
                surface?.onLongPress(.moved(CGSize(width: point.x - holdStart.x, height: point.y - holdStart.y)))
            case .ended:
                if isHolding {
                    surface?.onLongPress(.moved(CGSize(width: point.x - holdStart.x, height: point.y - holdStart.y)))
                    surface?.onLongPress(.ended)
                }
                isHolding = false
            case .cancelled, .failed:
                if isHolding { surface?.onLongPress(.cancelled) }
                isHolding = false
            default: break
            }
        }

        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let translation = CGSize(recognizer.translation(in: view))
            switch recognizer.state {
            case .began:
                isPanning = true
                panBegan = ProcessInfo.processInfo.systemUptime
                let point = recognizer.location(in: view)
                let start = CGPoint(x: point.x - translation.width, y: point.y - translation.height)
                surface?.onPan(.began(start: start, translation: translation, size: view.bounds.size))
            case .changed:
                surface?.onPan(.changed(translation: translation, size: view.bounds.size))
            case .ended:
                isPanning = false
                let elapsed = ProcessInfo.processInfo.systemUptime - panBegan
                surface?.onPan(.ended(translation: translation, size: view.bounds.size, elapsed: elapsed))
            case .cancelled, .failed:
                if isPanning { surface?.onPan(.cancelled) }
                isPanning = false
            default:
                break
            }
        }

        @objc func pinched(_ recognizer: UIPinchGestureRecognizer) {
            if recognizer.state == .ended { surface?.onPinch(recognizer.scale) }
        }
    }
}

private extension CGSize {
    init(_ point: CGPoint) {
        self.init(width: point.x, height: point.y)
    }
}

// MARK: - Brightness and volume

/// The screen's brightness and the system volume, for the edge pans.
///
/// iOS has no API that sets the system volume; an `MPVolumeView`'s own slider does, as every
/// third-party player sets it. While that view is on screen iOS also leaves out its own volume
/// HUD, for the hardware buttons too — so the volume is observed, and the player shows its own
/// level whenever it changes.
@MainActor
@Observable
final class VideoSystemControls {
    /// The system volume, 0–1, as the audio session reports it.
    private(set) var volume: Double
    /// Bumped whenever the volume changes, by a pan or by the hardware buttons.
    private(set) var volumeChanges = 0

    @ObservationIgnored fileprivate weak var volumeView: MPVolumeView?
    @ObservationIgnored private var volumeObservation: NSKeyValueObservation?
    /// The brightness before the first pan changed it, put back when the player closes or the app
    /// leaves the foreground.
    @ObservationIgnored private var originalBrightness: CGFloat?
    /// Retain the actual display, not the host view, so disappearance can still restore it.
    @ObservationIgnored private weak var brightnessScreen: UIScreen?
    @ObservationIgnored private var reportedMissingSlider = false

    init() {
        volume = Double(AVAudioSession.sharedInstance().outputVolume)
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in
                self?.volume = Double(value)
                self?.volumeChanges += 1
            }
        }
    }

    private var screen: UIScreen? { volumeView?.window?.windowScene?.screen }

    var brightness: Double {
        Double(screen?.brightness ?? 0)
    }

    func setBrightness(_ level: Double) {
        guard level.isFinite, let screen else { return }
        if originalBrightness == nil {
            originalBrightness = screen.brightness
            brightnessScreen = screen
        }
        screen.brightness = CGFloat(VideoGestureMath.clampLevel(level))
    }

    func restoreBrightness() {
        guard let originalBrightness else { return }
        brightnessScreen?.brightness = originalBrightness
        self.originalBrightness = nil
        brightnessScreen = nil
    }

    func setVolume(_ level: Double) {
        guard level.isFinite else { return }
        guard let slider = volumeView?.subviews.lazy.compactMap({ $0 as? UISlider }).first else {
            if !reportedMissingSlider {
                reportedMissingSlider = true
                AppLogger.info("[Video] MPVolumeView has no slider; the volume pan does nothing", level: .error)
            }
            return
        }
        let value = VideoGestureMath.clampLevel(level)
        slider.setValue(Float(value), animated: false)
        slider.sendActions(for: .valueChanged)
        volume = value
    }
}

/// The `MPVolumeView` whose slider `VideoSystemControls` moves. It has to be on screen to set the
/// volume, so it is a single, nearly transparent point.
struct VideoVolumeHost: UIViewRepresentable {
    let controls: VideoSystemControls

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        controls.volumeView = view
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        controls.volumeView = view
    }
}
