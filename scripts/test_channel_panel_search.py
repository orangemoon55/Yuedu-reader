#!/usr/bin/env python3
"""Offline SOURCE-CONTRACT regressions, NOT UIKit/IME/device execution.
Run: python3 scripts/test_channel_panel_search.py
Native behavioral tests: ChannelPanelSearchEditingTests / ChannelPanelSearchUITests.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
HOME = (VIEWS / 'HomeView.swift').read_text()
FIELD = (VIEWS / 'ChannelPanelSearchField.swift').read_text()
PANEL = HOME.split('private struct ChannelPanelScrollView', 1)[1].split('private var channelPanel:', 1)[0]


def ios_branch(text):
    return text.split('#if os(iOS)', 1)[1].split('#else', 1)[0]


class ChannelSearchContracts(unittest.TestCase):
    def test_single_line_has_exact_height_at_both_layout_boundaries(self):
        self.assertIn('func sizeThatFits(', FIELD)
        self.assertIn('height: 46)', FIELD)
        self.assertIn('.frame(height: 46)', ios_branch(PANEL))
        self.assertIn('.frame(maxWidth: .infinity)', ios_branch(PANEL))
        self.assertNotIn('.frame(minHeight: 46)', PANEL)

    def test_entire_native_row_has_one_tap_only_activation_path(self):
        ios = ios_branch(PANEL)
        self.assertIn('ChannelPanelSearchField(text: $query)', ios)
        self.assertNotIn('searchFocused', ios)
        self.assertNotIn('searchEditing', PANEL)
        self.assertNotIn('.overlay', PANEL)
        self.assertNotIn('.onTapGesture', ios)
        self.assertNotIn('.focused(', FIELD)
        self.assertIn('leftView = icon', FIELD)
        self.assertIn('icon.isUserInteractionEnabled = false', FIELD)
        self.assertIn('makeUIViewController(context: Context) -> EditorController', FIELD)
        self.assertIn('struct ChannelPanelSearchField: UIViewControllerRepresentable', FIELD)
        self.assertIn('static func dismantleUIViewController(', FIELD)
        update = FIELD.split('func updateUIViewController(', 1)[1].split('static func dismantleUIViewController', 1)[0]
        self.assertIn('let field = owner.field', update)
        self.assertNotIn('ChannelPanelTextField(', update)
        self.assertNotIn('resignFirstResponder', update)
        self.assertNotIn('ChannelPanelEditorHost', FIELD)
        self.assertNotIn('UITapGestureRecognizer', FIELD)
        self.assertNotIn('activation.addTarget', FIELD)
        # UIKit, not an early forced responder change, arbitrates taps, selection
        # and cancellation. No manually re-routed subviews or fallback gestures.
        self.assertNotRegex(FIELD, r'\b(?:becomeFirstResponder|hitTest|touches\w+|beginEditingForPress)\b')
        self.assertNotIn('.gesture(', PANEL)
        self.assertNotIn('.highPriorityGesture(', PANEL)
        self.assertNotIn('.simultaneousGesture(', PANEL)
        self.assertNotIn('.disabled(', PANEL)
        self.assertNotIn('endEditing(', PANEL)
        for token in ('asyncAfter', 'DispatchQueue', 'Timer', 'Task {', 'Task.sleep', 'reloadInputViews'):
            self.assertNotIn(token, FIELD)

    def test_real_app_taps_precede_any_typing_and_include_keyboard_stability(self):
        ui = (ROOT / 'Tests/iOS-UI/ChannelPanelSearchUITests.swift').read_text()
        test = ui.split('func testSingleScreenTapAfterOrdinarySearch', 1)[1].split('func testCompactEditor', 1)[0]
        self.assertLess(test.index('"search.cancel"'), test.index('"home.filter"'))
        self.assertIn('for region in ["placeholder", "icon", "trailing"]', test)
        self.assertNotRegex(ui, r'\b(?:field|search)\.typeText\(')
        self.assertIn('app.typeText("zz999notachannel")', test)
        self.assertIn('app.typeText(name)', ui)
        self.assertIn('XCTAssertTrue(hit.waitForExistence', ui)
        click = test.split('field.coordinate(withNormalizedOffset:', 1)[1].split('app.typeText(', 1)[0]
        self.assertEqual(click.count('.tap()'), 1)
        self.assertLess(click.index('.tap()'), click.index('keyboard.waitForExistence'))
        self.assertIn('assertKeyboardStaysVisible', click)
        self.assertIn('thenDragTo:', test)
        self.assertIn('没有匹配的频道或片源', test)
        self.assertIn('title.frame.maxY, field.frame.minY', test)
        self.assertIn('field.frame.maxY, results.frame.minY', test)
        after_done = ui.split('done.tap()', 1)[1].split('app.buttons["sheet.close"]', 1)[0]
        self.assertEqual(after_done.count('.tap()'), 1)
        self.assertLess(after_done.index('waitForNonExistence'), after_done.index('search.coordinate('))
        self.assertLess(after_done.index('.tap()'), after_done.index('waitForExistence'))
        self.assertIn('assertKeyboardStaysVisible', after_done)
        self.assertNotIn('typeText(', after_done)

    def test_only_committed_text_publishes_and_model_sync_is_guarded(self):
        publish = FIELD.split('private func publishCommittedText', 1)[1].split('func textFieldDidChangeSelection', 1)[0]
        self.assertLess(publish.index('guard !applyingModel, field.markedTextRange == nil'), publish.index('parent.text = committed'))
        apply = FIELD.split('func applyModel(', 1)[1].split('@objc func changed', 1)[0]
        self.assertIn('lastPublishedText != parent.text, field.markedTextRange == nil', apply)
        self.assertIn('applyingModel = true', apply)
        self.assertIn('defer { applyingModel = false }', apply)
        self.assertIn('textFieldDidChangeSelection', FIELD)

    def test_clear_is_owned_by_native_editor_and_does_not_resign(self):
        clear = FIELD.split('@objc private func clearQuery()', 1)[1]
        self.assertLess(clear.index('discardingDraft = true'), clear.index('unmarkText()'))
        self.assertLess(clear.index('unmarkText()'), clear.index('discardingDraft = false'))
        self.assertIn('?.discardingDraft != true', FIELD)
        self.assertIn('text = ""', clear)
        self.assertIn('sendActions(for: .editingChanged)', clear)
        self.assertNotIn('resignFirstResponder()', clear)
        self.assertNotIn('Button {', ios_branch(PANEL))
        self.assertIn('home.channelPanel.search.clear', FIELD)

    def test_done_and_teardown_are_explicit_endpoints(self):
        done = FIELD.split('func textFieldShouldReturn', 1)[1].split('/// A native', 1)[0]
        self.assertLess(done.index('unmarkText()'), done.index('resignFirstResponder()'))
        self.assertEqual(FIELD.count('.resignFirstResponder()'), 2)
        self.assertIn('static func dismantleUIView', FIELD)

    def test_sheet_and_scroll_ancestry_does_not_own_editor_identity(self):
        body = HOME.split('    var body: some View {', 1)[1].split('    /// Commands originate', 1)[0]
        self.assertIn('ZStack { pagerContent }', body)
        self.assertIn('.fullScreenCover(isPresented: $showChannels, onDismiss: channelPanelDismissed)', body)
        self.assertNotIn('.sheet(isPresented: $showChannels', body)
        self.assertNotIn('.id(', body)
        self.assertLess(PANEL.index('ChannelPanelSearchField('), PANEL.index('ScrollView { content($query) }'))
        self.assertIn('.interactiveDismissDisabled()', PANEL)
        self.assertNotIn('.presentationContentInteraction(', PANEL)
        self.assertNotIn('searchEditing', PANEL)
        self.assertIn('.scrollDismissesKeyboard(.never)', PANEL)
        sheet = HOME.split('private var channelPanel:', 1)[1].split('private func channelPanelContent', 1)[0]
        self.assertIn('.scrollDismissesKeyboard(.never)', sheet)
        self.assertIn('.background(STVTheme.bg.ignoresSafeArea())', sheet)
        for modifier in ('.dsSheetChrome(', '.presentationDetents(', '.ignoresSafeArea(.keyboard'):
            self.assertNotIn(modifier, sheet)

    def test_root_keyboard_chrome_keeps_navigation_content_unconditional(self):
        # Read-only guard on a suspected ancestor: changing bar visibility must
        # not put NavigationStack/content in a different conditional branch.
        chrome = (ROOT / 'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaFloatingTabBar.swift').read_text()
        modifier = chrome.split('public struct MediaFloatingTabBarContainer', 1)[1]
        prefix, overlay = modifier.split('.overlay(alignment: .bottom)', 1)
        self.assertNotIn('if isPresented', prefix)
        self.assertIn('if isPresented', overlay)
        observer = (ROOT / 'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaFloatingKeyboardObserver.swift').read_text()
        self.assertIn('belongsToRoot(responder, observer: self)', observer)

    def test_changed_swift_has_no_tree_sitter_parse_errors(self):
        try:
            from tree_sitter import Language, Parser
            import tree_sitter_swift
        except ImportError:
            self.skipTest('optional Swift parser unavailable; no native compilation implied')
        parser = Parser(Language(tree_sitter_swift.language()))
        for path in [VIEWS / 'HomeView.swift', VIEWS / 'ChannelPanelSearchField.swift', VIEWS / 'DSOverlays.swift',
                     ROOT / 'Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift',
                     ROOT / 'Tests/iOS-UI/ChannelPanelSearchUITests.swift']:
            with self.subTest(file=str(path.relative_to(ROOT))):
                tree = parser.parse(path.read_bytes())
                self.assertFalse(tree.root_node.has_error, str(path))


if __name__ == '__main__':
    print('SOURCE CONTRACTS + syntax only; NOT device/keyboard/Swift typecheck evidence', flush=True)
    unittest.main(verbosity=2)
