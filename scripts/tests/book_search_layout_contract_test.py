#!/usr/bin/env python3
"""Book-source Search layout contracts; NOT native SwiftUI/XCTest execution.

Run: python3 scripts/tests/book_search_layout_contract_test.py
Old layout must fail: append --baseline b7655d4c
No network, builds, account access or project/manifest changes.
"""
import argparse
from pathlib import Path
import re
import subprocess
import unittest

parser = argparse.ArgumentParser(add_help=False)
parser.add_argument("--baseline")
args, remaining = parser.parse_known_args()
ROOT = Path(__file__).resolve().parents[2]


def source(relative):
    if args.baseline:
        return subprocess.check_output(
            ["git", "show", f"{args.baseline}:{relative}"], cwd=ROOT, text=True
        )
    return (ROOT / relative).read_text()


def without_comments(text):
    return re.sub(r"//[^\n]*", "", text)


HOST = source("Modules/Features/Search/SearchView.swift")
HOME = source("Modules/Features/Search/SearchCategoryHome.swift")
PAGE = source("Modules/Features/Explore/Home/DiscoveryFiveCategoryPage.swift")
CONTROLS = source("Modules/Features/Explore/Home/DiscoverySourceControls.swift")
SHOWCASE = source("Modules/Features/Explore/DiscoverShowcaseView.swift")
BOOK_SEARCH = source("Modules/Features/Search/BookSearchView.swift")
PAGE_BODY = PAGE.split("@ViewBuilder private var content:", 1)[0]
LIVE_CONTROLS = without_comments(CONTROLS)


class BookSearchLayoutContracts(unittest.TestCase):
    def test_correct_book_source_search_host_is_targeted(self):
        self.assertIn("SearchCategoryHome()", HOST)
        self.assertIn("DiscoverySourceCategoryPage(model: categories,", HOME)
        self.assertIn('accessibilityIdentifier("search.keywordField")', HOME)

    def test_source_search_does_not_mount_genre_shortcuts(self):
        self.assertNotIn("DiscoveryCategoryBar(", PAGE)
        self.assertNotIn("model.select(", PAGE_BODY)
        self.assertNotIn('accessibilityIdentifier("discovery.category.bar")', HOME + PAGE + CONTROLS)

    def test_category_slot_is_removed_not_hidden_or_left_empty(self):
        self.assertIn("struct DiscoverySourceControls: View", LIVE_CONTROLS)
        self.assertNotRegex(LIVE_CONTROLS, r"\bCatalog\b|\bcatalog\b")
        self.assertNotIn("@ViewBuilder", LIVE_CONTROLS)
        self.assertNotIn("EmptyView()", PAGE_BODY)
        self.assertNotIn(".hidden()", PAGE_BODY + LIVE_CONTROLS)
        self.assertNotIn(".opacity(0)", PAGE_BODY + LIVE_CONTROLS)

    def test_content_follows_intrinsic_controls_without_compensation(self):
        self.assertIn("VStack(spacing: 0)", PAGE_BODY)
        self.assertRegex(PAGE_BODY, r"\.id\(activation\)\s*\}\s*content\s*\}")
        for forbidden in (".offset(", "Spacer(", "Color.clear", ".safeAreaInset(",
                          ".padding(.top", ".padding(.bottom", ".frame(height:"):
            self.assertNotIn(forbidden, PAGE_BODY)
        # The toolbar only sizes its real buttons and conditional loading indicator.
        self.assertEqual(LIVE_CONTROLS.count(".frame(width: 32, height: 32)"), 3)
        self.assertIn(".fixedSize(horizontal: false, vertical: true)", LIVE_CONTROLS)
        self.assertNotIn(".offset(", LIVE_CONTROLS)
        self.assertNotRegex(LIVE_CONTROLS, r"\.padding\([^\n]*-\s*\d")
        self.assertRegex(LIVE_CONTROLS,
                         r"\.buttonStyle\(\.plain\)\s*if discover\.isLoadingItems")

    def test_keyword_field_and_current_source_submission_are_preserved(self):
        self.assertIn('TextField(localized("搜尋書名或作者"), text: $sourceSearchText)', HOME)
        self.assertIn(".onSubmit { submitSourceSearch() }", HOME)
        self.assertIn("sourceSearchText = \"\"", HOME)
        self.assertIn(".disabled(currentSearchSource == nil || navigation == nil)", HOME)
        self.assertIn(".trimmingCharacters(in: .whitespacesAndNewlines)", HOME)
        self.assertIn("SourceSearchRequest(sourceURL: source.bookSourceUrl, query: term)", HOME)
        self.assertIn("mode: .custom, selectedSourceURLs: [request.sourceURL]", HOME)

    def test_source_switch_settings_login_and_filter_runtime_are_preserved(self):
        for token in ('accessibilityIdentifier("discovery.source.more")',
                      'accessibilityIdentifier("discovery.category.change")',
                      "DiscoverPageSettingsSheet(discover: discover)",
                      "onOpenLogin(currentSource)", "onModelReady?(discover)",
                      "discover.filters.map", "onReload(values, visible,",
                      "guard !isLoginPresented else { pendingLoginReload = true; return }"):
            self.assertIn(token, CONTROLS)
        for token in ("onModelReady: { feed = $0 }", "model.reconcileSource(",
                      "model.switchSource(to: source)", "DiscoverySearchSourcePicker(",
                      ".sheet(item: $loginSource, onDismiss:"):
            self.assertIn(token, PAGE)
        self.assertIn("DSLayout.minimumTapTarget", CONTROLS)

    def test_mixed_feed_category_destinations_and_refresh_are_preserved(self):
        self.assertIn("SearchDiscoveryShowcasePage(discover: feed", PAGE)
        self.assertIn("DiscoverShowcaseView(", PAGE)
        self.assertIn("showsSourceControls: false", PAGE)
        self.assertIn("showsControlsRow: false", PAGE)
        self.assertIn("DiscoverRankedSectionsCarousel(", SHOWCASE)
        self.assertIn("DiscoverSectionView(", SHOWCASE)
        self.assertIn(".refreshable { discover.reload(forceRefresh: true) }", SHOWCASE)
        self.assertIn(".navigationDestination(for: DiscoveryCategoryChoice.self)", HOME)
        self.assertIn("DiscoveryBookList(model: categories.list(for: choice, source: source))", HOME)

    def test_results_scope_and_recent_search_remain_available(self):
        for token in ("SearchResult", "recent", "sessionScope"):
            self.assertIn(token, BOOK_SEARCH)
        self.assertIn("SearchView(initialQuery: request.query, sessionScope:", HOME)


if __name__ == "__main__":
    unittest.main(argv=[__file__] + remaining, verbosity=2)
