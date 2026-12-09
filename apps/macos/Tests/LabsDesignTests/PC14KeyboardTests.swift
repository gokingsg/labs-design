import AppKit
import LabsGraphCanvas
import LabsGraphCore
import XCTest
@testable import LabsDesign

@MainActor
final class PC14KeyboardTests: XCTestCase {
    private enum Key: CaseIterable {
        case backspace, delete, left, right, up, down, undo, selectAll

        @MainActor func event(in window: NSWindow) throws -> NSEvent {
            let key: (UInt16, String, NSEvent.ModifierFlags) = switch self {
            case .backspace: (51, "\u{7f}", [])
            case .delete: (117, "\u{f728}", [.function])
            case .left: (123, "\u{f702}", [.function, .numericPad])
            case .right: (124, "\u{f703}", [.function, .numericPad])
            case .up: (126, "\u{f700}", [.function, .numericPad])
            case .down: (125, "\u{f701}", [.function, .numericPad])
            case .undo: (6, "z", [.command])
            case .selectAll: (0, "a", [.command])
            }
            return try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: key.2,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key.1,
                charactersIgnoringModifiers: key.1, isARepeat: false, keyCode: key.0))
        }
    }

    @MainActor private struct Fixture {
        let window: NSWindow
        let canvas: GraphCanvasView
        let model: CanvasPageModel

        func send(_ key: Key) throws {
            let event = try key.event(in: window)
            if event.modifierFlags.contains(.command) {
                if window.performKeyEquivalent(with: event) { return }
                let responder = window.firstResponder
                if (responder as? NSTextView)?.hasMarkedText() != true {
                    // 离屏测试不激活应用；以本窗口第一响应者解析「编辑」菜单的目标。
                    let edit = NSMenu(title: "编辑")
                    edit.autoenablesItems = false
                    let undo = edit.addItem(withTitle: "撤销", action: #selector(UndoManager.undo), keyEquivalent: "z")
                    let selectAllAction = #selector(NSResponder.selectAll(_:))
                    let selectAll = edit.addItem(withTitle: "全选", action: selectAllAction, keyEquivalent: "a")
                    undo.target = responder?.undoManager
                    undo.isEnabled = responder?.undoManager?.canUndo == true
                    selectAll.target = responder
                    selectAll.isEnabled = responder?.responds(to: selectAllAction) == true
                    if edit.performKeyEquivalent(with: event) { return }
                }
                // 有标记文本时只派发按键，不用测试菜单强制执行编辑命令。
            }
            window.sendEvent(event)
        }

        func checkGraph(_ before: GraphDocument, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(model.document, before, file: file, line: line)
            XCTAssertEqual(canvas.selectedNodeIDs, ["brief"], file: file, line: line)
            XCTAssertTrue(model.canUndo, "画布的撤销历史未消耗", file: file, line: line)
        }
    }

    private func fixture() -> Fixture {
        _ = NSApplication.shared
        let model = CanvasPageModel(environment: .inert(), dataDirectory: nil)
        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: CGPoint(x: 50, y: 35))
        brief.id = "brief"
        var other = NodeCatalog.makeNode(definitionID: "io.image", position: CGPoint(x: 370, y: 35))
        other.id = "other"
        model.replaceDraft(GraphDocument(nodes: [brief, other]))
        XCTAssertTrue(model.apply(.moveNodes(["other": CGPoint(x: 400, y: 35)])))
        model.select(["brief"])
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 850, height: 550),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = canvas
        model.attach(canvas)
        window.makeKeyAndOrderFront(nil)
        return Fixture(window: window, canvas: canvas, model: model)
    }

    private func focusEditor(_ fixture: Fixture) async throws -> NSTextView {
        func find(_ view: NSView) -> NSTextView? {
            (view as? NSTextView) ?? view.subviews.lazy.compactMap(find).first
        }
        for _ in 0..<15 {
            fixture.canvas.layoutSubtreeIfNeeded()
            if let text = find(fixture.canvas) {
                XCTAssertTrue(fixture.window.makeFirstResponder(text))
                XCTAssertTrue(fixture.window.firstResponder === text)
                return text
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try XCTUnwrap(find(fixture.canvas))
    }

    func testDeleteAndBackspaceOnlyDeleteText() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        let text = try await focusEditor(f), before = f.model.document
        text.string = "甲乙丙"; text.setSelectedRange(NSRange(location: 1, length: 0))
        try f.send(.delete)
        XCTAssertEqual(text.string, "甲丙")
        f.checkGraph(before)
        try f.send(.backspace)
        XCTAssertEqual(text.string, "丙")
        f.checkGraph(before)
    }

    func testArrowKeysOnlyMoveInsertionPoint() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        let text = try await focusEditor(f), before = f.model.document
        text.string = "甲乙\n丙丁\n戊己"
        text.setSelectedRange(NSRange(location: 4, length: 0))
        for (key, index) in [(Key.left, 3), (.right, 4), (.up, 1), (.down, 4)] {
            try f.send(key)
            XCTAssertEqual(text.selectedRange(), NSRange(location: index, length: 0))
            f.checkGraph(before)
        }
    }

    func testCommandASelectsOnlyText() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        let text = try await focusEditor(f), before = f.model.document
        text.string = "甲乙丙"; text.setSelectedRange(NSRange(location: 1, length: 0))
        try f.send(.selectAll)
        XCTAssertEqual(text.selectedRange(), NSRange(location: 0, length: 3))
        f.checkGraph(before)
    }

    func testCommandZUndoesOnlyTextEdit() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        let text = try await focusEditor(f), before = f.model.document
        text.string = "甲乙丙"; text.setSelectedRange(NSRange(location: 3, length: 0))
        try f.send(.backspace)
        text.breakUndoCoalescing()
        XCTAssertEqual(text.string, "甲乙")
        XCTAssertTrue(text.undoManager?.canUndo == true)
        try f.send(.undo)
        XCTAssertEqual(text.string, "甲乙丙")
        f.checkGraph(before)
    }

    func testKeysDuringMarkedTextDoNotEnterCanvas() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        let text = try await focusEditor(f), before = f.model.document
        for key in Key.allCases {
            text.unmarkText()
            text.string = "汉字"; text.setSelectedRange(NSRange(location: 1, length: 0))
            text.setMarkedText("zhong", selectedRange: NSRange(location: 3, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertTrue(text.hasMarkedText(), "\(key)")
            try f.send(key)
            f.checkGraph(before)
            XCTAssertTrue(f.window.firstResponder === text, "\(key)")
        }
    }

    func testCanvasFocusDeletesAndUndoesGraph() async throws {
        for key in [Key.delete, .backspace] {
            let f = fixture(); defer { f.window.orderOut(nil) }
            XCTAssertTrue(f.window.makeFirstResponder(f.canvas))
            let before = f.model.document
            try f.send(key)
            XCTAssertEqual(f.model.document.nodes.map(\.id), ["other"])
            try f.send(.undo)
            XCTAssertEqual(f.model.document, before)
        }
    }

    func testKeyDownForwardedToCanvasDoesNotChangeGraphWhileEditorHasFocus() async throws {
        let f = fixture(); defer { f.window.orderOut(nil) }
        _ = try await focusEditor(f)
        let before = f.model.document
        // 子响应者不消费按键时，keyDown 可以沿响应链抵达父视图；模拟最后一跳。
        for key in [Key.backspace, .delete, .undo, .selectAll] {
            let event = try key.event(in: f.window)
            if event.modifierFlags.contains(.command) {
                XCTAssertFalse(f.canvas.performKeyEquivalent(with: event))
            }
            f.canvas.keyDown(with: event)
            f.checkGraph(before)
        }
    }
}
