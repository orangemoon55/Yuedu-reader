#!/usr/bin/env python3
"""Offline source contracts, NOT native/iOS or WebKit execution evidence.

Run: python3 scripts/test_html_history_removal.py
No package resolution, network, credentials, fixture migrations, or user-data writes.
"""
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Packages/YingxiaFilmUI/Sources"
UI = SOURCES / "YingxiaFilmUI/Upstream"
CORE = SOURCES / "YingxiaFilmCore"


def block(text, marker):
    start = text.index("{", text.index(marker))
    depth, cursor = 1, start + 1
    while depth:
        depth += (text[cursor] == "{") - (text[cursor] == "}")
        cursor += 1
    return text[start + 1:cursor - 1]


class HTMLHistoryRemovalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.store = (UI / "Store.swift").read_text()
        cls.media = block((CORE / "MediaPush.swift").read_text(), "public final class LocalMediaLibrary:")
        cls.policy = block(cls.store, "private func isRemovedHTMLHistory(")
        cls.resume = block(cls.store, "func resume(_ entry:")
        cls.restore = block(cls.store, "func resumeHistory(")
        cls.client = block(cls.store, "func historyClient(")

    def test_detection_is_limited_to_owned_local_records(self):
        origin = "context.origin == LocalMediaLibrary.origin"
        local = "LocalMediaLibrary.isLocalSource(context.sourceKey)"
        self.assertIn(origin, self.policy)
        self.assertIn(local, self.policy)
        self.assertIn("else { return false }", self.policy)
        self.assertLess(self.policy.index(origin), self.policy.index("html-media-"))
        self.assertLess(self.policy.index(local), self.policy.index("html-media-"))
        # A cat/Python title that happens to have an html-like ID remains that source's title.
        self.assertNotIn(".mode", self.policy)
        self.assertNotIn(".request.input", self.policy)

    def test_legacy_html_id_is_blocked_even_with_missing_or_undecodable_dto(self):
        self.assertIn('if context.videoID.hasPrefix("html-media-") { return true }', self.policy)
        self.assertLess(self.policy.index('hasPrefix("html-media-")'),
                        self.policy.index("LocalMediaLibrary.shared.record("))

    def test_both_dto_markers_block_html_not_only_the_newest_format(self):
        self.assertIn("record.requiresHTMLSelection == true || record.htmlHome != nil", self.policy)
        self.assertIn("sourceKey: context.sourceKey, id: context.videoID", self.policy)
        self.assertIn("else { return false }", self.policy)

    def test_sync_resume_refuses_before_creating_a_task(self):
        guard = "guard !isRemovedHTMLHistory(entry.context) else { cancelResume(); error = Self.removedHTMLHistoryMessage; return }"
        self.assertIn(guard, self.resume)
        for action in ("resumingHistoryID = entry.id", "Task { await resumeHistory"):
            self.assertLess(self.resume.index(guard), self.resume.index(action))

    def test_direct_async_resume_refuses_before_resolution_or_playback(self):
        guard = "guard !isRemovedHTMLHistory(entry.context) else { cancelResume(); error = Self.removedHTMLHistoryMessage; return }"
        self.assertIn(guard, self.restore)
        for action in ("resumeFile(", "historyClient(entry)", "client.detail(", "client.playback(", "playing = catalogChannel("):
            self.assertLess(self.restore.index(guard), self.restore.index(action))

    def test_history_detail_routes_do_not_get_a_local_html_client(self):
        self.assertIn("!isRemovedHTMLHistory(entry.context) else { return nil }", self.client)
        self.assertLess(self.client.index("!isRemovedHTMLHistory"),
                        self.client.index("LocalMediaLibrary.shared.client("))
        phone = block((UI / "WatchNowPhone.swift").read_text(), "private func resume(_ entry:")
        self.assertIn("let client = store.historyClient(entry)", phone)
        self.assertRegex(phone, r"else\s*\{\s*store\.resume\(entry\)")
        tv = block((UI / "WatchNowTV.swift").read_text(), "private func detailsRoute(")
        self.assertIn("let client = store.historyClient(entry) else { return nil }", tv)

    def test_store_has_no_html_bridge_or_cold_resolver_dependency(self):
        for old_path in ("LocalHTMLHomeActions", "restoredClient(", "htmlResolution", "resolveHistory(", "WKWebView", "LocalHTMLHomeStore"):
            self.assertNotIn(old_path, self.store)
        # Legacy implementation may remain compiled, but no production call site may revive it.
        calls = subprocess.run(
            ["rg", "-n", "-F", "LocalHTMLHomeActions.restoredClient(", str(SOURCES), "-g", "*.swift"],
            text=True, capture_output=True,
        )
        self.assertEqual(1, calls.returncode, calls.stdout + calls.stderr)

    def test_unavailable_message_is_explicit_and_does_not_request_reimport(self):
        match = re.search(r'removedHTMLHistoryMessage = "([^"]+)"', self.store)
        self.assertIsNotNone(match)
        for text in ("HTML 来源已移除", "无法继续播放", "已保留"):
            self.assertIn(text, match[1])
        for text in ("重新导入", "当前来源", "返回首页"):
            self.assertNotIn(text, match[1])

    def test_rejection_only_reads_metadata_and_clears_pending_resume(self):
        for forbidden in ("save(", "remove(", "removeItem", "write(", "register(", "registerHTML(", "URLSession", "Task {", "resolve(", "activeID"):
            self.assertNotIn(forbidden, self.policy)
        cancel = block(self.store, "func cancelResume()")
        self.assertIn("resumeTask?.cancel()", cancel)
        self.assertIn("resumingHistoryID = nil", cancel)
        self.assertNotIn("playing =", cancel)

    def test_html_dto_and_original_registration_are_retained(self):
        record = block(self.media, "public struct Record: Codable, Sendable")
        self.assertIn("public let requiresHTMLSelection: Bool?", record)
        self.assertIn("public let htmlHome: HTMLHomePlayback.History?", record)
        register = block(self.media, "public func registerHTML(")
        self.assertIn("requiresHTMLSelection: true, htmlHome: htmlHome", register)
        self.assertIn("JSONDecoder().decode(Record.self, from: data)", self.media)
        self.assertTrue((CORE / "HTMLHomePlayback.swift").is_file())
        self.assertTrue((CORE / "LocalHTMLHomeStore.swift").is_file())

    def test_regular_url_push_and_file_records_have_no_html_marker(self):
        register = block(self.media, "public func register(_ request:")
        self.assertIn("requiresHTMLSelection: nil, htmlHome: nil", register)
        self.assertIn("MediaPush.directVideo(request, sniff: mode == .sniff)", register)
        client = block(self.media, "public func client(sourceKey:")
        self.assertIn("record.requiresHTMLSelection == true ? client.withLocalPlaybackPlans([:]) : client", client)
        self.assertIn("return resumeFile(", self.restore)

    def test_cat_python_and_push_keep_source_identity_and_retry(self):
        for route in ("PlaybackHistoryContext.sourceIdentity", "$0.sourceKey == entry.context.sourceKey",
                      "CatalogClient(site: site, origin: config.origin, jarURL: config.spiderURL).applying(config)",
                      "PushMediaLibrary.shared.record(", "client.withPushInput(push.input, flags: push.flags)"):
            self.assertIn(route, self.client)
        self.assertIn("cached: site.type == 3 || site.type == 4", self.restore)
        retry = self.restore.split("do { channel = try await client.playback(episode) }", 1)[1]
        for action in ("try Task.checkCancellation()", "video = try await client.detail(entry.context.videoID)",
                       "entry.context.episode(in: video.episodes)", "channel = try await client.playback(refreshed)"):
            self.assertIn(action, retry)
        self.assertIn("playing == previousPlayback", self.restore)
        self.assertIn("historyScope == selectedScope", self.restore)


if __name__ == "__main__":
    unittest.main(verbosity=2)
