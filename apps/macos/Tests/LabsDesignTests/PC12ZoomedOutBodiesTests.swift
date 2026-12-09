import AppKit
@testable import LabsGraphCanvas
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户实测（2026-12-09）：缩小后节点体位置显示「占位 · 说明」很奇怪。
/// 现在缩小时画节点体卸载前的快照；不再出现「占位」字样。
@MainActor
final class PC12ZoomedOutBodiesTests: XCTestCase {
    private static func canvasView(in view: NSView) -> GraphCanvasView? {
        if let canvas = view as? GraphCanvasView { return canvas }
        return view.subviews.lazy.compactMap { canvasView(in: $0) }.first
    }

    func testZoomedOutCanvasDrawsBodySnapshots() async throws {
        let model = CanvasPageModel()
        let app = AppModel()
        app.route = .canvas
        let host = NSHostingView(rootView: CanvasPage(model: model, initialInspector: false, bindWorkspace: false)
            .environmentObject(app).environmentObject(WorkspaceStore(projects: [])).frame(width: 1200, height: 800))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1200, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        let canvas = try XCTUnwrap(Self.canvasView(in: host))
        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: CGPoint(x: 0, y: 0))
        brief.id = "brief"
        brief.data.params["value"] = .string("年会主视觉，主题「同行」")
        var image = NodeCatalog.makeNode(definitionID: "io.image", position: CGPoint(x: 360, y: 0))
        image.id = "img"
        model.apply(.addNodes([brief, image]))
        canvas.setZoom(1, anchor: .zero)
        for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        XCTAssertEqual(canvas.bodies.count, 2, "100% 时两个节点体都挂载")

        canvas.setZoom(0.4, anchor: .zero)
        for _ in 0..<3 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        XCTAssertTrue(canvas.bodies.isEmpty, "缩小到 50% 以下仍卸载节点体（性能）")
        XCTAssertEqual(Set(canvas.bodySnapshots.keys), ["brief", "img"], "卸载前留下快照，缩小时画快照而不是占位文字")

        let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        if let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] {
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("缩小-节点快照.png"), options: .atomic)
        }

        model.apply(.removeNodes(["img"]))
        canvas.setZoom(0.35, anchor: .zero)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(canvas.bodySnapshots["img"], "删除节点后丢弃快照")
    }

    /// 切出再回来：同一个模型挂到新建的画布视图上，缩放仍在 50% 以下，没有旧快照可用。
    func testReturningToZoomedOutCanvasRendersSnapshots() async throws {
        let model = CanvasPageModel()
        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: .zero)
        brief.id = "brief"
        brief.data.params["value"] = .string("年会主视觉")
        var image = NodeCatalog.makeNode(definitionID: "io.image", position: CGPoint(x: 360, y: 0))
        image.id = "img"
        model.apply(.addNodes([brief, image]))
        for round in 0..<2 {
            let app = AppModel()
            app.route = .canvas
            let host = NSHostingView(rootView: CanvasPage(model: model, initialInspector: false, bindWorkspace: false)
                .environmentObject(app).environmentObject(WorkspaceStore(projects: [])).frame(width: 1200, height: 800))
            let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1200, height: 800),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
            let canvas = try XCTUnwrap(Self.canvasView(in: host))
            if round == 0 { canvas.setZoom(0.4, anchor: .zero) }
            XCTAssertLessThan(canvas.viewport.zoom, 0.5)
            for _ in 0..<8 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
            XCTAssertTrue(canvas.bodies.isEmpty)
            XCTAssertEqual(Set(canvas.bodySnapshots.keys), ["brief", "img"], "第 \(round + 1) 次打开：缩小状态也有节点快照，不是空白卡片")
            if round == 1, let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] {
                let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
                canvas.cacheDisplay(in: canvas.bounds, to: rep)
                try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("缩小-切页返回.png"), options: .atomic)
            }
            window.orderOut(nil)
            window.contentView = nil
        }
    }
}
