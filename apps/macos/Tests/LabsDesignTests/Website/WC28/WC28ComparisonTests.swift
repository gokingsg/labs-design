import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import LabsDesign

@MainActor final class WC28ComparisonTests: XCTestCase {
    private func press(_ title: String, in window: NSWindow) throws {
        let view = try XCTUnwrap(window.contentView)
        let size = view.bounds.size
        // 通过真实窗口坐标触发按钮，覆盖从未呈现过的首次 sheet。
        if title == "采用整页方案", let dir = ProcessInfo.processInfo.environment["LABS_WC28_EVIDENCE"] {
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("方案对比.png"))
        }
        let offset = title == "方案对比" ? CGPoint(x: 142, y: 23) :
            title == "关闭" ? CGPoint(x: 57, y: 41) : CGPoint(x: 80, y: size.height - 90)
        let location = view.convert(CGPoint(x: size.width - offset.x, y: view.isFlipped ? offset.y : size.height - offset.y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw WebsiteError("等待窗口状态超时")
    }

    func testCompareFromRealButtonThenDismissReopenApplyUndo() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let model = f.model
        model.stage = .design
        let before = model.draft
        let host = NSHostingView(rootView: WebsiteDesignStage(model: model).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 800),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
            window.contentView = nil
        }
        func ready(_ view: NSView) -> Int {
            if let web = view as? WKWebView { return web.url != nil && !web.isLoading ? 1 : 0 }
            return view.subviews.reduce(0) { $0 + ready($1) }
        }
        try await waitFor { ready(host) == 1 }
        for action in ["关闭", "采用整页方案"] {
            try press("方案对比", in: window)
            try await waitFor { window.attachedSheet != nil }
            try await Task.sleep(for: .milliseconds(450))
            let sheet = try XCTUnwrap(window.attachedSheet)
            print("窗口尺寸", sheet.frame.size)
            guard sheet.frame.width >= 800, sheet.frame.height >= 560 else {
                return XCTFail("方案对比出现空白模态窗口")
            }
            try await waitFor { sheet.contentView.map(ready) == 2 }
            try press(action, in: sheet)
            try await waitFor { window.attachedSheet == nil }
            if action == "关闭" { XCTAssertEqual(model.draft, before) }
        }
        XCTAssertNotEqual(model.draft.appearance, before.appearance)
        model.undo()
        XCTAssertEqual(model.draft.appearance, before.appearance)
        XCTAssertEqual(model.draft.blocks, before.blocks)
        XCTAssertTrue(model.versions.isEmpty)
    }
}
