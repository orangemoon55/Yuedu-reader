import SwiftUI
import UIKit
import XCTest
@testable import IDJNativeUI

/// Requires Xcode/iOS; not executed by the Linux offline checks.
@MainActor
final class ChannelPanelSearchEditingTests: XCTestCase {
    private final class Model: ObservableObject {
        @Published var query = ""
        @Published var revision = 0
        var focus: [Bool] = []
    }
    private struct Harness: View {
        @ObservedObject var model: Model
        var body: some View {
            VStack {
                ChannelPanelSearchField(text: $model.query) { model.focus.append($0) }
                    .frame(height: 46)
                Text("Parent redraw \(model.revision)")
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

    func testParentRedrawKeepsSameEditorAndDoesNotEndEditing() {
        let (model, window, host, editor) = render()
        defer { window.isHidden = true }
        guard let native = editor as? ChannelPanelTextField else { return XCTFail("Expected a native editor") }
        XCTAssertFalse(native.isFirstResponder)
        for x in [CGFloat(12), native.bounds.midX, native.bounds.maxX - 12] {
            let point = CGPoint(x: x, y: native.bounds.midY)
            let hit = window.hitTest(native.convert(point, to: window), with: nil)
            XCTAssertTrue(hit === native, "Not a direct editor hit at \(x)")
        }
        native.beginEditingForPress(at: CGPoint(x: 12, y: 23))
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
    }

    func testMarkedDraftSurvivesModelRedrawAndCommitsOnce() {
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
        XCTAssertTrue(editor.isFirstResponder)
    }

    func testNativeClearKeepsResponderAndDoneEndsIt() {
        let (model, window, _, editor) = render()
        defer { window.isHidden = true }
        XCTAssertTrue(editor.becomeFirstResponder())
        editor.insertText("红果")
        let clear = editor.rightView as! UIButton
        // A hostless XCTest has no UIApplicationMain, so UIKit cannot dispatch a
        // control event (`UIApp is nil`). Verify the real wiring, then invoke the
        // same target action directly. This covers clearQuery, not event routing.
        XCTAssertTrue(clear.allTargets.contains(editor))
        XCTAssertEqual(clear.actions(forTarget: editor, forControlEvent: .touchUpInside), ["clearQuery"])
        _ = editor.perform(NSSelectorFromString("clearQuery"))
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(editor.text, "")
        XCTAssertTrue(editor.isFirstResponder)
        editor.insertText("新")
        XCTAssertEqual(model.query, "新")
        XCTAssertEqual(editor.delegate?.textFieldShouldReturn?(editor), true)
        XCTAssertFalse(editor.isFirstResponder)
        guard let native = editor as? ChannelPanelTextField else { return XCTFail("Expected editor") }
        native.beginEditingForPress(at: CGPoint(x: native.bounds.maxX - 8, y: 23))
        XCTAssertTrue(native.isFirstResponder)
        XCTAssertEqual(model.focus, [true, false, true])
    }
}
