#!/usr/bin/env python3
"""Channel sheet focus/gesture source contracts; not evidence of a software keyboard."""
from pathlib import Path
import unittest

VIEWS = Path(__file__).resolve().parents[1] / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
FIELD = (VIEWS / 'ChannelPanelSearchField.swift').read_text()
HOME = (VIEWS / 'HomeView.swift').read_text()


class ChannelFocusTests(unittest.TestCase):
    def test_editor_taps_take_priority_over_ancestor_dismiss_not_selection_or_pan(self):
        gestures = FIELD.split('shouldReceive touch:', 1)[1].split('@objc func activate', 1)[0]
        self.assertNotIn('!field.isFirstResponder', gestures)  # protect caret taps too
        self.assertIn('hit.isDescendant(of: clear)', gestures)
        self.assertIn('view === field || view.isDescendant(of: field)', gestures)
        priority = gestures.split('shouldBeRequiredToFailBy', 1)[1]
        for guard in ('as? UITapGestureRecognizer', 'numberOfTapsRequired == 1',
                      'numberOfTouchesRequired == 1', 'ancestor !== field', 'field.isDescendant(of: ancestor)'):
            self.assertIn(guard, priority)
        self.assertNotIn('window.addGestureRecognizer', FIELD)

    def test_one_live_request_after_dispatch_and_sheet_transition(self):
        focus = FIELD.split('@objc func activate(', 1)[1].split('func applyModel', 1)[0]
        self.assertLess(focus.index('tap.state == .ended, !clearing'), focus.index('RunLoop.main.perform'))
        self.assertIn('host.transitionCoordinator', focus)
        self.assertIn('!context.isCancelled', focus)
        self.assertEqual(FIELD.count('.becomeFirstResponder()'), 1)
        commit = focus.split('let commit', 1)[1].split('field.becomeFirstResponder()', 1)[0]
        for guard in ('pendingActivation == request', 'pendingActivation = nil', 'field.window === window',
                      'field.hostController === host', 'field.delegate === self', 'window.isKeyWindow',
                      '.foregroundActive', '!host.isBeingDismissed', '!field.isFirstResponder'):
            self.assertIn(guard, commit)
        for endpoint in ('dismantleUIView(', 'shouldReceive touch:', 'textFieldShouldReturn('):
            self.assertIn('pendingActivation = nil', FIELD.split(endpoint, 1)[1].split('}', 1)[0])
        for token in ('asyncAfter', 'sleep(', 'reloadInputViews', 'makeKey', 'override func resignFirstResponder'):
            self.assertNotIn(token, FIELD)

    def test_search_not_under_scroll_or_decorative_hit_regions(self):
        panel = HOME.split('private struct ChannelPanelScrollView', 1)[1].split('private var channelPanel:', 1)[0]
        editor, results = panel.split('ScrollView { content($query) }')
        self.assertIn('.allowsHitTesting(false)', editor)
        self.assertIn('.zIndex(1)', editor)
        self.assertIn('.contentShape(.interaction, Rectangle())', results)


if __name__ == '__main__':
    unittest.main(verbosity=2)
