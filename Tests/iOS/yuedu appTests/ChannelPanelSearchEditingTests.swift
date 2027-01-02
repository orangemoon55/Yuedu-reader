import SwiftUI
import UIKit
import XCTest
@testable import IDJNativeUI

/// Requires Xcode/iOS; not executed by the Linux offline checks.
@MainActor
final class ChannelPanelSearchEditingTests: XCTestCase {
    private final class Model: ObservableObject {
        var commits: [String] = []
        @Published var query = "" { didSet { commits.append(query) } }
        @Published var revision = 0
        var focus: [Bool] = []
    }
    private struct Harness: View {
        @ObservedObject var model: Model
        var body: some View {
            VStack(spacing: 0) {
                Text("频道管理").padding()
                ChannelPanelSearchField(text: $model.query) { model.focus.append($0) }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .padding(.horizontal, 18)
                ScrollView {
                    Text("Parent redraw \(model.revision)")
                    Text(model.query)
                }
                .scrollDismissesKeyboard(.never)
            }
        }
    }
    private func field(in view: UIView) -> UITextField? {
        if let field = view as? UITextField { return field }
        return view.subviews.compactMap { field(in: $0) }.first
    }
    private func render() -> (Model, UIWindow, UIHostingController<Harness>, UITextField) {
        let model = Model()
        let host = UIHostingController(rootView: Harness(model: model))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        return (model, window, host, field(in: host.view)!)
    }

    private func requireApplicationHost() throws {
        _ = try XCTUnwrap(UIApplication.shared.delegate, "UIKit tests require UIApplicationMain and an app delegate")
        XCTAssertEqual(Bundle.main.bundleURL.pathExtension, "app", "XCTest must be injected into a real application")
        XCTAssertTrue(Thread.isMainThread)
    }

    func testParentRedrawKeepsSameEditorAndDoesNotEndEditing() throws {
        try requireApplicationHost()
        // Actual early releases must work immediately, with or without a
        // keyboard notification. There is no responder lockout period.
        let (model, window, host, editor) = render()
        defer { window.isHidden = true }
        guard let native = editor as? ChannelPanelTextField else { return XCTFail("Expected a native editor") }
        XCTAssertFalse(native.isFirstResponder)
        for x in [CGFloat(12), native.bounds.midX, native.bounds.maxX - 12] {
            let point = CGPoint(x: x, y: native.bounds.midY)
            let hit = window.hitTest(native.convert(point, to: window), with: nil)
            // UIKit may hit an internal text view. No overlaid sibling, button
            // or SwiftUI header should own any part of the idle editor.
            XCTAssertTrue(hit === native || hit?.isDescendant(of: native) == true, "Missed editor at \(x)")
            XCTAssertFalse(hit is UIButton)
        }
        XCTAssertTrue(model.focus.isEmpty)
        // App-hosted XCTest exercises real UIKit control dispatch, not physical taps.
        // The one-tap/keyboard assertions live in ChannelPanelSearchUITests.
        XCTAssertTrue(native.becomeFirstResponder())
        XCTAssertTrue(native.isFirstResponder)
        editor.insertText("a")
        for revision in 1...20 {
            model.revision = revision
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            XCTAssertTrue(field(in: host.view) === editor)
            XCTAssertTrue(editor.isFirstResponder, "Unexpected resign at redraw \(revision)")
        }
        XCTAssertEqual(model.query, "a")
        XCTAssertEqual(model.focus, [true])
        XCTAssertEqual(editor.bounds.height, 46, accuracy: 1)
        // Exercise immediate release/re-entry on this same field, without
        // simulating elapsed time or depending on a software keyboard.
        for _ in 0..<3 {
            XCTAssertTrue(editor.resignFirstResponder())
            XCTAssertFalse(editor.isFirstResponder)
            XCTAssertTrue(editor.becomeFirstResponder())
            XCTAssertTrue(editor.isFirstResponder)
            XCTAssertTrue(field(in: host.view) === editor)
        }
        XCTAssertEqual(model.focus, [true, false, true, false, true, false, true])
        XCTAssertEqual(model.commits, ["a"])
    }

    private func checkWindowGeometryChangesKeepTheSameActiveEditor() {
        let (model, window, host, editor) = render()
        defer { window.isHidden = true }
        XCTAssertTrue(editor.becomeFirstResponder())
        editor.insertText("layout")
        XCTAssertEqual(model.query, "layout")
        for height: CGFloat in [760, 680, 844, 720, 844] {
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            host.view.frame = window.bounds
            host.view.setNeedsLayout()
            window.layoutIfNeeded()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            XCTAssertTrue(field(in: host.view) === editor, "Editor replaced at height \(height)")
            XCTAssertTrue(editor.isFirstResponder, "Responder ended at height \(height)")
            XCTAssertEqual(editor.text, "layout")
            XCTAssertEqual(model.query, "layout")
            XCTAssertEqual(editor.bounds.height, 46, accuracy: 1)
        }
        XCTAssertEqual(model.focus, [true])
    }

    func testMarkedDraftSurvivesModelRedrawAndCommitsOnce() throws {
        try requireApplicationHost()
        checkWindowGeometryChangesKeepTheSameActiveEditor()
        let (model, window, host, editor) = render()
        defer { window.isHidden = true }
        XCTAssertTrue(editor.becomeFirstResponder())
        editor.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0))
        editor.sendActions(for: .editingChanged)
        XCTAssertNotNil(editor.markedTextRange)
        XCTAssertEqual(model.query, "", "A pinyin draft must not drive filtering")
        model.revision += 1
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(editor.text, "zhong")
        XCTAssertNotNil(editor.markedTextRange)
        editor.setMarkedText("中", selectedRange: NSRange(location: 1, length: 0))
        editor.unmarkText()
        editor.sendActions(for: .editingChanged)
        XCTAssertEqual(model.query, "中")
        editor.delegate?.textFieldDidChangeSelection?(editor)
        editor.sendActions(for: .editingChanged)
        XCTAssertEqual(model.commits, ["中"], "Neither drafts nor duplicate commits drive filtering")
        XCTAssertTrue(editor.isFirstResponder)
        // A stale redraw may not replace committed UIKit text or move the caret.
        model.query = "stale"
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(editor.text, "中")
        editor.insertText("文")
        XCTAssertEqual(model.query, "中文")
        // The workbench reset is the one allowed programmatic change while editing.
        model.query = ""
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(editor.text, "")
        XCTAssertTrue(editor.isFirstResponder)
        editor.insertText("再输")
        XCTAssertEqual(model.query, "再输")
        XCTAssertEqual(model.focus, [true])
    }

    func testNativeClearKeepsResponderAndDoneEndsIt() throws {
        try requireApplicationHost()
        let (model, window, _, editor) = render()
        defer { window.isHidden = true }
        XCTAssertTrue(editor.becomeFirstResponder())
        editor.insertText("红果")
        XCTAssertEqual(model.query, "红果")
        let clear = editor.rightView as! UIButton
        // Exercise the actual button -> clearQuery -> editingChanged event chain.
        // A real UIApplication host is required for both UIKit dispatch steps.
        XCTAssertTrue(clear.allTargets.contains(editor))
        XCTAssertEqual(clear.actions(forTarget: editor, forControlEvent: .touchUpInside), ["clearQuery"])
        clear.sendActions(for: .touchUpInside)
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(editor.text, "")
        XCTAssertTrue(editor.isFirstResponder)
        editor.insertText("旧")
        XCTAssertEqual(model.query, "旧")
        let commits = model.commits
        editor.setMarkedText("xin", selectedRange: NSRange(location: 3, length: 0))
        XCTAssertNotNil(editor.markedTextRange)
        clear.sendActions(for: .touchUpInside)
        XCTAssertNil(editor.markedTextRange)
        XCTAssertEqual(model.commits, commits + [""], "Clear must not briefly publish the marked draft")
        XCTAssertEqual(editor.text, "")
        XCTAssertTrue(editor.isFirstResponder)
        editor.insertText("新")
        XCTAssertEqual(model.query, "新")
        XCTAssertEqual(editor.delegate?.textFieldShouldReturn?(editor), true)
        XCTAssertFalse(editor.isFirstResponder)
        model.revision += 1
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        XCTAssertFalse(editor.isFirstResponder, "A redraw after Done must not reopen editing")
        XCTAssertEqual(model.focus, [true, false])
        XCTAssertEqual(editor.text, "新")
        let edge = CGPoint(x: editor.bounds.maxX - 8, y: editor.bounds.midY)
        let hit = window.hitTest(editor.convert(edge, to: window), with: nil)
        XCTAssertTrue(hit === editor || hit?.isDescendant(of: editor) == true)
        // With committed text, UIKit may route the trailing point to this field's
        // own native clear control. It must never land in a sibling SwiftUI button.
        if let button = hit as? UIButton {
            XCTAssertTrue(button === (editor.rightView as? UIButton))
            XCTAssertEqual(button.accessibilityIdentifier, "home.channelPanel.search.clear")
        }
        XCTAssertTrue(editor.becomeFirstResponder())
        XCTAssertTrue(editor.isFirstResponder)
        XCTAssertEqual(model.focus, [true, false, true])
    }
}
