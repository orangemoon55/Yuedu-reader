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

    static func target(start: CGFloat, current: CGFloat, velocity: CGFloat, count: Int) -> Int {
        guard count > 1, start.isFinite, current.isFinite else { return 0 }
        let from = position(offset: start, width: 1, count: count)
        let now = position(offset: current, width: 1, count: count)
        let delta = now - from
        let direction: CGFloat
        if velocity.isFinite && abs(velocity) >= 0.25 { direction = velocity > 0 ? 1 : -1 }
        else if abs(delta) >= 0.12 { direction = delta > 0 ? 1 : -1 }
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
        view.delegate = nil
    }

    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        private var model: DiscoverHeroPager
        private var moving = false
        private var beganAtRest = false
        private var start: CGFloat = 0
        private var target: Int?

        init(_ model: DiscoverHeroPager) { self.model = model }

        func update(_ new: DiscoverHeroPager, view: UIScrollView) {
            let reset = new.generation != model.generation || new.command != model.command ||
                new.width != model.width || new.count != model.count
            model = new
            // Ordinary renders during a swipe (including new metadata) must never
            // write an offset back into the native drag or its deceleration.
            guard new.width.isFinite, new.width > 0, !moving || reset else { return }
            if reset { moving = false; beganAtRest = false; target = nil }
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
            beganAtRest = false
            moving = true
            target = nil
            start = progress(scrollView)
            model.onMove(start)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if moving { model.onMove(progress(scrollView)) }
        }

        func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            guard moving else { return }
            let state = scrollView.panGestureRecognizer.state
            let page = state == .cancelled || state == .failed ? model.selection :
                DiscoverHeroPaging.target(start: start, current: progress(scrollView),
                                           velocity: velocity.x, count: model.count)
            target = page
            targetContentOffset.pointee = CGPoint(x: CGFloat(page) * model.width, y: 0)
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard moving, !decelerate else { return }
            if let target, abs(progress(scrollView) - CGFloat(target)) * model.width > 1 {
                scrollView.setContentOffset(CGPoint(x: CGFloat(target) * model.width, y: 0), animated: true)
            } else { settle(scrollView) }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle(scrollView) }
        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle(scrollView) }

        private func settle(_ view: UIScrollView) {
            guard moving, !view.isDragging else { return }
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
