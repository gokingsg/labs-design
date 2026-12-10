import AppKit
import LabsGraphCore
@testable import LabsGraphCanvas
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户建议（2026-12-09）：专业画布常驻，切出再回来不重建、不重新加载。
@MainActor
final class PC12ResidentCanvasTests: XCTestCase {
    private static func canvases(in view: NSView) -> [GraphCanvasView] {
        ((view as? GraphCanvasView).map { [$0] } ?? []) + view.subviews.flatMap { canvases(in: $0) }
    }

    func testCanvasSurvivesRouteSwitch() async throws {
        let app = AppModel()
        app.route = .canvas
        let scratch = CanvasDataDirectory.testScratch.appendingPathComponent("A6-resident-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = ProjectLibrary(locations: .scratch(scratch))
        let store = WorkspaceStore(projects: [])
        store.attach(library)
        let host = NSHostingView(rootView: RootView().environmentObject(app)
            .environmentObject(store).environmentObject(library).frame(width: 1400, height: 900))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1400, height: 900),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        func settle() async throws { for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() } }
        try await settle()
        let canvas = try XCTUnwrap(Self.canvases(in: host).first)
        let model = try XCTUnwrap(canvas.delegate as? CanvasPageModel)
        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: .zero)
        brief.id = "brief"
        model.apply(.addNodes([brief]))
        canvas.setZoom(1, anchor: .zero)
        try await settle()
        canvas.setZoom(0.4, anchor: .zero)
        try await settle()
        let mounted = try XCTUnwrap(canvas.bodies["brief"], "缩小后节点体仍挂载、可操作")
        window.makeFirstResponder(canvas)

        app.route = .projects
        try await settle()
        XCTAssertFalse(window.firstResponder === canvas, "隐藏的画布交出键盘焦点，别的页面按删除键不会删节点")
        app.route = .canvas
        try await settle()
        let again = Self.canvases(in: host)
        XCTAssertEqual(again.count, 1)
        XCTAssertTrue(again.first === canvas, "切回来是同一块画布，不重建")
        XCTAssertEqual(canvas.viewport.zoom, 0.4, accuracy: 0.001)
        XCTAssertTrue(canvas.bodies["brief"] === mounted, "节点体仍是原来那个，不必重建")
    }
}
