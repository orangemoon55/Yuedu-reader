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
        self.assertIn('.frame(height: 46)\n                .background', PANEL)
        self.assertNotIn('.frame(minHeight: 46)', PANEL)

    def test_uikit_editing_feedback_is_not_swiftui_focus_control(self):
        self.assertIn('@State private var searchEditing = false', PANEL)
        self.assertIn('#if !os(iOS)\n        @FocusState', PANEL)
        ios = ios_branch(PANEL)
        self.assertIn('searchEditing = editing', ios)
        self.assertNotIn('searchFocused', ios)
        self.assertNotIn('.focused(', FIELD)
        self.assertNotRegex(FIELD, r'\.becomeFirstResponder\s*\(')
        self.assertNotIn('asyncAfter', FIELD)
        self.assertNotIn('Timer', FIELD)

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
        self.assertIn('unmarkText()', clear)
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
        self.assertIn('.sheet(isPresented: $showChannels', body)
        self.assertNotIn('.id(', body)
        self.assertLess(PANEL.index('ChannelPanelSearchField('), PANEL.index('ScrollView { content($query) }'))
        self.assertIn('.interactiveDismissDisabled(searchEditing)', PANEL)
        self.assertIn('.scrollDismissesKeyboard(.never)', PANEL)
        sheet = HOME.split('private var channelPanel:', 1)[1].split('private func channelPanelContent', 1)[0]
        self.assertIn('.scrollDismissesKeyboard(.never)', sheet)
        self.assertIn('.dsSheetChrome([.large])', sheet)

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
        for path in [VIEWS / 'HomeView.swift', VIEWS / 'ChannelPanelSearchField.swift',
                     ROOT / 'Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift',
                     ROOT / 'Tests/iOS-UI/ChannelPanelSearchUITests.swift']:
            with self.subTest(file=str(path.relative_to(ROOT))):
                tree = parser.parse(path.read_bytes())
                self.assertFalse(tree.root_node.has_error, str(path))


if __name__ == '__main__':
    print('SOURCE CONTRACTS + syntax only; NOT device/keyboard/Swift typecheck evidence', flush=True)
    unittest.main(verbosity=2)
