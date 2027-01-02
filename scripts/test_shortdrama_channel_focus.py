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
                      'pendingActivation', 'transitionCoordinator', 'hostController'):
            self.assertNotIn(token, FIELD)
        self.assertIn('final class ChannelPanelTextField: UITextField', FIELD)
        self.assertEqual(FIELD.count('ChannelPanelTextField(frame:'), 1)
        self.assertEqual(FIELD.count('container.addSubview(field)'), 1)
        self.assertIn('return owner', FIELD)
        # A parent may always present or dismiss, even during keyboard startup.
        # Ban the veto entirely instead of testing one exception in that veto.
        for token in ('presentedViewController', 'textFieldShouldEndEditing', 'protectsOpening',
                      'keyboardDidShowNotification', 'NotificationCenter', 'systemUptime',
                      'override var canResignFirstResponder'):
            self.assertNotIn(token, FIELD)
        self.assertIn('icon.isUserInteractionEnabled = false', FIELD)
        for token in ('hitTest(', 'point(inside', 'touchesBegan', 'touchesEnded', 'touchesCancelled',
                      'touchesMoved', 'beginEditingForPress', 'beginTracking', 'sendEvent(', '.touchDown'):
            self.assertNotIn(token, FIELD)
        self.assertIn('rightView = clear', FIELD)
        self.assertIn('rightViewMode = .never', FIELD)
        self.assertIn('clearQuery', FIELD)

    def test_only_uikit_activates_and_done_does_not_reactivate(self):
        for token in ('becomeFirstResponder', 'asyncAfter', 'DispatchQueue', 'RunLoop.main', 'Timer',
                      'Task {', 'sleep(', 'reloadInputViews', 'makeKey', 'override func resignFirstResponder',
                      'UIApplication.shared', '.onTapGesture', 'FocusState'):
            self.assertNotIn(token, FIELD)
        self.assertEqual(FIELD.count('.touchUpInside'), 1)
        self.assertIn('clear.addTarget(self, action: #selector(clearQuery), for: .touchUpInside)', FIELD)
        tests = (Path(__file__).resolve().parents[1]/'Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift').read_text()
        self.assertIn('window.hitTest(native.convert(point, to: window)', tests)
        self.assertIn('hit === native || hit?.isDescendant(of: native) == true', tests)
        self.assertIn('native.bounds.midX, native.bounds.maxX - 12', tests)
        self.assertIn('window.hitTest(editor.convert(edge, to: window)', tests)
        self.assertEqual(tests.count('XCTAssertFalse(hit is UIButton)'), 1)
        self.assertIn('XCTAssertTrue(button === (editor.rightView as? UIButton))', tests)
        self.assertIn('home.channelPanel.search.clear', tests)
        self.assertIn('XCTAssertEqual(model.focus, [true, false])', tests)
        self.assertIn('XCTAssertEqual(model.focus, [true, false, true])', tests)
        self.assertIn('XCTAssertEqual(model.commits, ["中"]', tests)
        self.assertIn('XCTAssertEqual(model.commits, commits + [""]', tests)

    def test_steady_viewport_and_native_input_ownership(self):
        panel = HOME.split('private struct ChannelPanelScrollView', 1)[1].split('private var channelPanel:', 1)[0]
        self.assertNotIn('.id(', panel)
        self.assertLess(panel.index('ChannelPanelSearchField('), panel.index('ScrollViewReader { proxy in'))
        self.assertIn('proxy.scrollTo(ChannelResultsAnchor.top, anchor: .top)', panel)
        self.assertEqual(HOME.count('.id(ChannelResultsAnchor.top)'), 1)
        apply = FIELD.split('func applyModel(', 1)[1].split('@objc func changed', 1)[0]
        self.assertLess(apply.index('if field.isFirstResponder'), apply.index('field.text = parent.text'))
        self.assertIn('guard parent.text.isEmpty, field.text == lastPublishedText', apply)
        clear = FIELD.split('@objc private func clearQuery()', 1)[1]
        self.assertLess(clear.index('text = ""'), clear.index('discardingDraft = false'))
        self.assertLess(clear.index('discardingDraft = false'), clear.index('sendActions(for: .editingChanged)'))

    def test_search_not_under_scroll_or_decorative_hit_regions(self):
        panel = HOME.split('private struct ChannelPanelScrollView', 1)[1].split('private var channelPanel:', 1)[0]
        editor, results = panel.split('ScrollView { content($query) }')
        self.assertIn('.allowsHitTesting(false)', editor)
        self.assertIn('.zIndex(1)', editor)
        self.assertIn('.contentShape(.interaction, Rectangle())', results)
        bars = (VIEWS / 'DSOverlays.swift').read_text()
        self.assertIn('stackedBars: Bool = false', bars)
        self.assertIn('if #available(iOS 26.0, *), !stackedBars {', bars)
        self.assertIn('VStack(spacing: 0) { header; content; footer }', bars)
        self.assertIn('stackedBars: true', HOME.split('return DSSheet("频道管理"', 1)[1].split('{', 1)[0])
        self.assertEqual(HOME.count('.fullScreenCover(isPresented: $showChannels, onDismiss: channelPanelDismissed)'), 1)
        self.assertNotIn('.sheet(isPresented: $showChannels', HOME)
        dismiss = HOME.split('private func channelPanelDismissed()', 1)[1].split('private var channelPanel:', 1)[0]
        self.assertLess(dismiss.index('channelFolderDestination = nil'), dismiss.index('switch destination'))
        self.assertIn('showNewFolderSheet = true', dismiss)
        self.assertIn('editingFolder = folder', dismiss)
        self.assertNotIn('asyncAfter', HOME.split('private func channelPanelContent(', 1)[1].split('private var onboardingSheet:', 1)[0])


if __name__ == '__main__':
    unittest.main(verbosity=2)
