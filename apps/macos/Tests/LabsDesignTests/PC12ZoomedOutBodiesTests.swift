import AppKit
@testable import LabsGraphCanvas
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户反馈（2026-12-10）：缩放低于 50% 时节点体换成静态快照，看起来和真节点一样却点不动。
/// 现在任何缩放下节点体都挂载、可操作，不再有快照。
@MainActor
final class PC12ZoomedOutBodiesTests: XCTestCase {
    private static func canvasView(in view: NSView) -> GraphCanvasView? {
        if let canvas = view as? GraphCanvasView { return canvas }
        return view.subviews.lazy.compactMap { canvasView(in: $0) }.first
    }

    func testZoomedOutCanvasKeepsBodiesMounted() async throws {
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

        for zoom in [0.4, GraphCanvasView.zoomRange.lowerBound] {
            canvas.setZoom(zoom, anchor: .zero)
            for _ in 0..<3 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
            XCTAssertEqual(Set(canvas.bodies.keys), ["brief", "img"], "缩放 \(zoom) 时节点体仍挂载、可操作")
        }

        let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        if let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] {
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("缩小-节点快照.png"), options: .atomic)
        }

        model.apply(.removeNodes(["img"]))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(canvas.bodies["img"], "删除节点后卸载节点体")
    }

    /// 切出再回来、或一打开就是缩小状态（用户的草稿存着 48.5%）：节点体照常挂载。
    func testReturningToZoomedOutCanvasMountsBodies() async throws {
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
            XCTAssertEqual(Set(canvas.bodies.keys), ["brief", "img"], "第 \(round + 1) 次打开：缩小状态下节点体也挂载、可操作")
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
