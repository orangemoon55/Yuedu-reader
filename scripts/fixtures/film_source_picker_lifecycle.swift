// Appended to the actual LocalHomeSourcePicker owner by test_film_source_navigation.py.
// This exercises owner transitions, not SwiftUI/UIKit presentation or device playback.
@main struct FilmSourcePickerLifecycleFixture {
    @MainActor static func main() {
        let picker = LocalHomeSourcePicker()
        precondition(picker.presented == nil && !picker.blocksInput)

        // A Python choice cannot apply before the modal's completion callback.
        picker.present(.python)
        picker.choose(.site(Site(key: "python-A")))
        precondition(picker.presented == nil && picker.blocksInput)
        // Native nil writes, reentrant taps and reopen requests cannot lose/replace it.
        picker.close()
        picker.choose(.site(Site(key: "python-B")))
        picker.present(.sites)
        precondition(picker.presented == nil && picker.blocksInput)
        guard case .site(let site)? = picker.didDismiss() else { preconditionFailure("lost site") }
        precondition(site.key == "python-A" && !picker.blocksInput)
        precondition(picker.didDismiss() == nil)

        // Cancellation/swipe dismissal leaves the existing source alone.
        picker.present(.sites)
        picker.close()
        precondition(picker.blocksInput)
        precondition(picker.didDismiss() == nil && !picker.blocksInput)

        // HTML/native Home uses the same once-only completion path.
        picker.present(.html)
        picker.choose(.home)
        precondition(picker.blocksInput && picker.presented == nil)
        guard case .home? = picker.didDismiss() else { preconditionFailure("lost home") }
        precondition(!picker.blocksInput && picker.didDismiss() == nil)

        // The owner can be reused without a stale pending site or home.
        picker.present(.python)
        precondition(picker.presented == .python)
        picker.close()
        precondition(picker.didDismiss() == nil)
        print("PASS: picker owner lifecycle")
    }
}
