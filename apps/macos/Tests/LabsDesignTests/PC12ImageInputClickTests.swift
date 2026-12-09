import AppKit
import LabsGraphCanvas
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户实测（2026-12-09）：参考图节点的「添加图片」「项目素材」点击无反应。
/// 与应用一致：整页 CanvasPage 承载画布，向按钮位置发送真实鼠标事件，确认文件面板 / 素材表单出现。
@MainActor
final class PC12ImageInputClickTests: XCTestCase {
    private static func canvasView(in view: NSView) -> GraphCanvasView? {
        if let canvas = view as? GraphCanvasView { return canvas }
        return view.subviews.lazy.compactMap { canvasView(in: $0) }.first
    }

    private func click(_ name: String, offset: CGPoint, zoom: Double = 1) async throws -> (panel: Bool, sheet: Bool, hit: String) {
        let scratch = CanvasDataDirectory.testScratch.appendingPathComponent("image-click-\(UUID().uuidString)", isDirectory: true)
        let library = ProjectLibrary(locations: .scratch(scratch))
        defer {
            withExtendedLifetime(library) {}
            try? FileManager.default.removeItem(at: scratch)
        }
        let model = CanvasPageModel(dataDirectory: scratch)
        model.attach(library: library)
        let app = AppModel()
        app.route = .canvas
        let host = NSHostingView(rootView: CanvasPage(model: model).environmentObject(app)
            .environmentObject(WorkspaceStore(projects: [])).frame(width: 1400, height: 900))
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 1400, height: 900),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        let canvas = try XCTUnwrap(Self.canvasView(in: host))
        var image = NodeCatalog.makeNode(definitionID: "io.image", position: .zero)
        image.id = "img"
        model.apply(.addNodes([image]))
        canvas.setZoom(zoom, anchor: .zero)
        for _ in 0..<4 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        let node = try XCTUnwrap(model.document.nodes.first)
        let origin = canvas.viewPoint(fromCanvas: canvas.frame(of: node).origin)
        let point = CGPoint(x: origin.x + offset.x * zoom, y: origin.y + offset.y * zoom)
        let inWindow = canvas.convert(point, to: nil)
        let root = try XCTUnwrap(window.contentView)
        let hit = root.hitTest(root.superview?.convert(inWindow, from: nil) ?? inWindow).map { "\(type(of: $0))" } ?? "nil"
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(500))
        let panels = NSApp.windows.filter { $0 is NSOpenPanel && $0.isVisible }
        let sheet = window.attachedSheet != nil
        panels.forEach { $0.close() }
        if let attached = window.attachedSheet { window.endSheet(attached) }
        print("\(name)：命中 \(hit)，文件面板 \(panels.count)，表单 \(sheet)")
        return (!panels.isEmpty, sheet, hit)
    }

    func testImageNodeButtonsReceiveClicksInsideCanvasPage() async throws {
        let add = try await click("添加图片", offset: CGPoint(x: 65, y: 211))
        XCTAssertTrue(add.panel || add.sheet, "「添加图片」应打开文件面板（命中 \(add.hit)）")
        let assets = try await click("项目素材", offset: CGPoint(x: 182, y: 211))
        XCTAssertTrue(assets.sheet, "「项目素材」应弹出素材表单（命中 \(assets.hit)）")
    }

    func testImageNodeButtonsReceiveClicksWhenZoomedOut() async throws {
        let add = try await click("添加图片 70%", offset: CGPoint(x: 65, y: 211), zoom: 0.7)
        XCTAssertTrue(add.panel, "缩小后「添加图片」应打开文件面板（命中 \(add.hit)）")
        let assets = try await click("项目素材 70%", offset: CGPoint(x: 182, y: 211), zoom: 0.7)
        XCTAssertTrue(assets.sheet, "缩小后「项目素材」应弹出素材表单（命中 \(assets.hit)）")
    }
}
