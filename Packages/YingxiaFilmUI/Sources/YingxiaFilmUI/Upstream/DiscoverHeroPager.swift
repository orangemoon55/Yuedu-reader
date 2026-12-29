import Foundation

/// One page per completed flick. Never trust a stale index or a zero-width layout.
enum DiscoverHeroPaging {
    // Compare stable title keys after any deferred catalog refresh has been applied.
    static func shouldNotify(from previous: String?, to requested: String, selected: String?) -> Bool {
        guard let previous else { return false }
        return previous != requested && selected == requested
    }
    static func position(offset: CGFloat, width: CGFloat, count: Int) -> CGFloat {
        guard count > 0, width.isFinite, width > 0, offset.isFinite else { return 0 }
        return min(max(offset / width, 0), CGFloat(count - 1))
    }

    // Distances are in pages. Short completions should not crawl, even if the
    // finger stops before lifting. A flick must still follow one physical page.
    static func snapTime(distance: CGFloat, velocity: CGFloat) -> TimeInterval {
        let span = min(1, abs(Double(distance)))
        let speed = velocity.isFinite ? min(2, abs(Double(velocity))) : 0
        return max(0.105, 0.120 + span * 0.075 - speed * 0.025)
    }

    static func eased(_ time: Double) -> CGFloat {
        let t = max(0, min(1, time))
        return CGFloat(1 - (1 - t) * (1 - t) * (1 - t))
    }

    static func target(start: CGFloat, current: CGFloat, velocity: CGFloat, count: Int) -> Int {
        guard count > 1, start.isFinite, current.isFinite else { return 0 }
        let from = position(offset: start, width: 1, count: count)
        let now = position(offset: current, width: 1, count: count)
        let delta = now - from
        let direction: CGFloat
        if velocity.isFinite && abs(velocity) >= 0.20 { direction = velocity > 0 ? 1 : -1 }
        else if abs(delta) >= 0.085 { direction = delta > 0 ? 1 : -1 }
        else { return Int(now.rounded()) }
        let proposed = from.rounded() + direction
        return Int(min(max(proposed, 0), CGFloat(count - 1)))
    }
}

#if os(iOS)
import SwiftUI
import UIKit

/// Native touch surface only: never hosts, recycles or indexes into SwiftUI cells.
/// The transparent scroll view drives both the SwiftUI foreground and the backdrop.
struct DiscoverHeroPager: UIViewRepresentable {
    let width: CGFloat
    let count: Int
    let selection: Int
    let generation: UUID
    let command: UUID
    let onMove: (CGFloat) -> Void
    let onCommit: (Int) -> Void
    let onEnd: (Int) -> Void
    let onTap: (Int) -> Void

    final class HorizontalScroll: UIScrollView {
        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === panGestureRecognizer {
                let velocity = panGestureRecognizer.velocity(in: self)
                guard abs(velocity.x) > abs(velocity.y) else { return false }
            }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
        let view = HorizontalScroll()
        view.backgroundColor = .clear
        view.contentInsetAdjustmentBehavior = .never
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.bounces = false
        view.delaysContentTouches = false
        view.isDirectionalLockEnabled = true
        view.decelerationRate = .fast
        view.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        tap.require(toFail: view.panGestureRecognizer)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIScrollView, context: Context) {
        context.coordinator.update(self, view: view)
    }

    static func dismantleUIView(_ view: UIScrollView, coordinator: Coordinator) {
        coordinator.stopSnap()
        view.delegate = nil
    }

    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        private var model: DiscoverHeroPager
        private var moving = false
        private var beganAtRest = false
        private var start: CGFloat = 0
        private var target: Int?
        private var snapLink: CADisplayLink?
        private weak var snapView: UIScrollView?
        private var snapStart: CFTimeInterval = 0
        private var snapDuration: TimeInterval = 0
        private var snapFrom: CGFloat = 0
        private var releaseVelocity: CGFloat = 0

        func stopSnap() {
            snapLink?.invalidate()
            snapLink = nil
            snapView = nil
        }

        init(_ model: DiscoverHeroPager) { self.model = model }

        func update(_ new: DiscoverHeroPager, view: UIScrollView) {
            let reset = new.generation != model.generation || new.command != model.command ||
                new.width != model.width || new.count != model.count
            model = new
            // Ordinary renders during a swipe (including new metadata) must never
            // write an offset back into the native drag or its deceleration.
            guard new.width.isFinite, new.width > 0, !moving || reset else { return }
            if reset { stopSnap(); moving = false; beganAtRest = false; target = nil }
            let size = CGSize(width: new.width * CGFloat(new.count), height: 1)
            if view.contentSize != size { view.contentSize = size }
            let point = CGPoint(x: new.width * CGFloat(new.selection), y: 0)
            if view.contentOffset != point || reset { view.setContentOffset(point, animated: false) }
        }

        private func progress(_ view: UIScrollView) -> CGFloat {
            DiscoverHeroPaging.position(offset: view.contentOffset.x, width: model.width, count: model.count)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view as? UIScrollView else { return false }
            beganAtRest = !moving && !view.isDecelerating && !view.isDragging
            // Interrupt the old motion without opening the poster under a new finger.
            if snapLink != nil && !view.isDragging { settle(view) }
            return true
        }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view as? UIScrollView, tap.state == .ended else { return }
            guard beganAtRest, !moving, !view.isDragging, !view.isDecelerating else {
                if moving && !view.isDragging { settle(view) }
                return
            }
            let page = progress(view)
            guard abs(page - page.rounded()) < 0.001 else { return }
            model.onTap(Int(page.rounded()))
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            stopSnap()
            releaseVelocity = 0
            beganAtRest = false
            moving = true
            target = nil
            start = progress(scrollView)
            model.onMove(start)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard moving else { return }
            let anchor = start.rounded()
            let value = min(anchor + 1, max(anchor - 1, progress(scrollView)))
            model.onMove(value)
        }

        func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            guard moving else { return }
            let state = scrollView.panGestureRecognizer.state
            let page = state == .cancelled || state == .failed ? model.selection :
                DiscoverHeroPaging.target(start: start, current: progress(scrollView),
                                           velocity: velocity.x, count: model.count)
            // The system owns pan recognition, not the long inertial tail.
            // Commit once at lift; no feedback for a cancelled pan or a bounce.
            targetContentOffset.pointee = scrollView.contentOffset
            guard target == nil else { return }
            target = page
            releaseVelocity = velocity.x
            if page != model.selection { model.onCommit(page) }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard moving else { return }
            let page = target ?? model.selection
            let distance = CGFloat(page) - progress(scrollView)
            guard !UIAccessibility.isReduceMotionEnabled, abs(distance) * model.width > 1 else {
                settle(scrollView); return
            }
            stopSnap()
            snapView = scrollView
            snapFrom = progress(scrollView)
            snapDuration = DiscoverHeroPaging.snapTime(distance: distance, velocity: releaseVelocity)
            snapStart = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(advance(_:)))
            snapLink = link
            link.add(to: .main, forMode: .common)
        }

        @objc private func advance(_ link: CADisplayLink) {
            guard link === snapLink else { return }
            guard let view = snapView, moving, !view.isDragging else { stopSnap(); return }
            if view.window == nil { settle(view); return }
            let time = (link.targetTimestamp - snapStart) / snapDuration
            if time >= 1 { settle(view); return }
            let end = CGFloat(target ?? model.selection)
            let page = snapFrom + (end - snapFrom) * DiscoverHeroPaging.eased(time)
            view.setContentOffset(CGPoint(x: page * model.width, y: 0), animated: false)
        }

        private func settle(_ view: UIScrollView) {
            guard moving, !view.isDragging else { return }
            stopSnap()
            moving = false
            // An interrupted pan may never supply a target. Do not manufacture a turn.
            let page = target ?? model.selection
            target = nil
            view.setContentOffset(CGPoint(x: CGFloat(page) * model.width, y: 0), animated: false)
            model.onEnd(page)
        }
    }
}
#endif
