#!/usr/bin/env python3
"""Offline source-contract checks for ConfigCenter WebView diagnostics.

This does not compile Swift or exercise WebKit/UIKit; it only guards the
privacy/lifecycle instrumentation contract in the source.
"""
from pathlib import Path

SOURCE = (
    Path(__file__).resolve().parents[1]
    / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/WebSignInView.swift"
)
text = SOURCE.read_text(encoding="utf-8")
start = text.index("struct ConfigCenterView: View {")
end = text.index("/// Opens a sign-in code", start)
config_center = text[start:end]

required = (
    'Diagnostics.shared.record(.info, "config.center", "open start reload=\\(reload)")',
    'Diagnostics.shared.record(.warning, "config.center", "open no-address")',
    'Diagnostics.shared.record(.info, "config.center", "open address-ready")',
    'event = "scene active"',
    'event = "scene inactive"',
    'event = "scene background"',
    'Diagnostics.shared.record(.info, "config.center", "webview mounted")',
    'Diagnostics.shared.record(.info, "config.center", "webview dismantle")',
    '"mainframe navigation start"',
    '"mainframe navigation finish"',
    '"mainframe navigation fail"',
    '"mainframe navigation provisional-fail"',
    '"web content process terminated"',
    'func webViewWebContentProcessDidTerminate(_ webView: WKWebView)',
)
for token in required:
    assert token in config_center, f"missing diagnostic contract: {token}"

# Logging remains event-only; no URL, error text, UI text, or web data may be added.
for line in config_center.splitlines():
    if 'Diagnostics.shared.record' not in line:
        continue
    lowered = line.lower()
    for forbidden in ("url", "host", "path", "query", "cookie", "storage", "value", "text", "localizeddescription", "message.body"):
        assert forbidden not in lowered, f"possible sensitive log field ({forbidden}): {line.strip()}"

# No page script or message bridge is added to the config-center WebView.
for forbidden in ("WKUserScript", "addUserScript", "evaluateJavaScript", "WKScriptMessageHandler", "window.webkit"):
    assert forbidden not in config_center, f"unexpected page instrumentation: {forbidden}"

print("PASS: ConfigCenter diagnostics source contract (not a WebKit/Xcode runtime test)")
