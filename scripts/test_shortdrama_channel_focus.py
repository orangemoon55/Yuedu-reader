#!/usr/bin/env python3
"""Channel sheet focus/gesture source contracts; not evidence of a software keyboard."""
from pathlib import Path
import unittest

VIEWS = Path(__file__).resolve().parents[1] / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
FIELD = (VIEWS / 'ChannelPanelSearchField.swift').read_text()
HOME = (VIEWS / 'HomeView.swift').read_text()


class ChannelFocusTests(unittest.TestCase):
    def test_the_first_hit_belongs_to_the_native_field_not_a_sibling(self):
        for token in ('UITapGestureRecognizer','addGestureRecognizer','ChannelPanelEditorHost',
                      'pendingActivation', 'transitionCoordinator', 'hostController', 'presentedViewController'):
            self.assertNotIn(token, FIELD)
        hit = FIELD.split('override func hitTest(',1)[1].split('override func touchesBegan',1)[0]
        for marker in ('super.hitTest(point, with: event)', '!isFirstResponder',
                       'bounds.contains(point) else { return hit }', 'return self'):
            self.assertIn(marker, hit)
        self.assertIn('rightView = clear', FIELD)
        self.assertIn('rightViewMode = .never', FIELD)
        self.assertIn('clearQuery', FIELD)

    def test_press_does_not_wait_for_touch_up_or_reactivate_after_done(self):
        press = FIELD.split('override func touchesBegan(',1)[1].split('override func leftViewRect',1)[0]
        self.assertLess(press.index('beginEditingForPress('),press.index('super.touchesBegan('))
        self.assertEqual(FIELD.count('becomeFirstResponder()'),1)
        for token in ('touches.count == 1', 'isEnabled', 'isUserInteractionEnabled', 'alpha > 0.01',
                      'let window, !window.isHidden', 'bounds.contains(point)', 'delegate != nil',
                      '!isFirstResponder', 'canBecomeFirstResponder'):
            self.assertIn(token,press)
        for token in ('asyncAfter','RunLoop.main','sleep(', 'reloadInputViews', 'makeKey', 'override func resignFirstResponder'):
            self.assertNotIn(token, FIELD)
        tests = (Path(__file__).resolve().parents[1]/'Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift').read_text()
        self.assertIn('window.hitTest(native.convert(point, to: window)',tests)
        self.assertGreaterEqual(tests.count('native.beginEditingForPress('),2)
        self.assertIn('XCTAssertEqual(model.focus, [true, false, true])',tests)

    def test_search_not_under_scroll_or_decorative_hit_regions(self):
        panel = HOME.split('private struct ChannelPanelScrollView', 1)[1].split('private var channelPanel:', 1)[0]
        editor, results = panel.split('ScrollView { content($query) }')
        self.assertIn('.allowsHitTesting(false)', editor)
        self.assertIn('.zIndex(1)', editor)
        self.assertIn('.contentShape(.interaction, Rectangle())', results)


if __name__ == '__main__':
    unittest.main(verbosity=2)
