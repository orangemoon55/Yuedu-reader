#!/usr/bin/env python3
"""Channel sheet focus/gesture source contracts; not evidence of a software keyboard."""
from pathlib import Path
import unittest

VIEWS = Path(__file__).resolve().parents[1] / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
FIELD = (VIEWS / 'ChannelPanelSearchField.swift').read_text()
HOME = (VIEWS / 'HomeView.swift').read_text()


class ChannelFocusTests(unittest.TestCase):
    def test_first_tap_uses_idle_native_control_and_leaves_selection_to_uikit(self):
        self.assertNotIn('UITapGestureRecognizer', FIELD)
        self.assertNotIn('window.addGestureRecognizer', FIELD)
        for marker in ['ChannelPanelEditorHost', 'addSubview(editor)', 'addSubview(activation)',
                       'activation.isAccessibilityElement = false', 'activation.frame = bounds',
                       'editor.frame = bounds', 'host.activation.addTarget', 'for: .touchUpInside',
                       'host.activation.removeTarget']:
            self.assertIn(marker, FIELD)
        self.assertIn('activation.isHidden = true',FIELD.split('func textFieldDidBeginEditing',1)[1].split('func textFieldDidEndEditing',1)[0])
        self.assertIn('activation.isHidden = false',FIELD.split('func textFieldDidEndEditing',1)[1])

    def test_first_attempt_is_synchronous_and_only_one_guarded_completion(self):
        focus = FIELD.split('@objc func activate(', 1)[1].split('func applyModel', 1)[0]
        self.assertLess(focus.index('attempt()'), focus.index('RunLoop.main.perform'))
        self.assertIn('controller.transitionCoordinator', focus)
        self.assertIn('!context.isCancelled', focus)
        self.assertEqual(FIELD.count('.becomeFirstResponder()'), 1)
        self.assertEqual(focus.count('attempt()'), 2)
        self.assertIn('pendingActivation = nil', focus)
        commit = focus.split('let attempt', 1)[1].split('field.becomeFirstResponder()', 1)[0]
        for guard in ('pendingActivation == request', 'field.window === window',
                      'field.hostController === controller', 'field.delegate === self', '!window.isHidden',
                      '.foregroundActive', '!controller.isBeingDismissed', '!field.isFirstResponder'):
            self.assertIn(guard, commit)
        for endpoint in ('dismantleUIView(', 'textFieldShouldReturn('):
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
