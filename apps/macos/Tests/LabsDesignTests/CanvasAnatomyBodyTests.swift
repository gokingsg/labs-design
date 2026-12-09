import AppKit
import LabsAlpha
@testable import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasAnatomyBodyTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }

    func testDefaultBriefAndBottomActionReplayEvidence() async throws {
        let replay = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let history = root.appendingPathComponent("apps/macos/.build/pc13-tmp/body-\(UUID().uuidString)")
        defer { if FileManager.default.fileExists(atPath: history.path) { try? FileManager.default.removeItem(at: history) } }
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("fixture"))])
        let environment = CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: history,
                                               liveTransport: { replay }, credentials: { store }, executors: StandardExecutors.all)
        let model = CanvasPageModel(environment: environment)
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.frame = CGRect(x: 0, y: 0, width: 1240, height: 500)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: canvas.bounds.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        window.orderFrontRegardless()
        window.makeKey()
        defer { window.orderOut(nil); window.contentView = nil }
        model.attach(canvas)
        var brief = node("brief", "io.brief", x: 40)
        brief.data.params["value"] = "年会主视觉，主题「同行」，为活动标题留出空间。"
        let m1 = node("m1", "M1", x: 398), out = node("out", "io.output", x: 855)
        let wires = [GraphEdge(id: "brief_to_m1", source: brief.id, sourceHandle: "text", target: m1.id, targetHandle: "brief"),
                     GraphEdge(id: "m1_to_out", source: m1.id, sourceHandle: "candidates", target: out.id, targetHandle: "result")]
        XCTAssertTrue(model.apply(.batch([.addNodes([brief, m1, out])] + wires.map(GraphCommand.connect))))
        try await settle(canvas)
        XCTAssertEqual(canvas.viewport.zoom, 1)
        for node in model.document.nodes {
            XCTAssertEqual(canvas.frame(of: node).width, NodeCatalog.standard.definition(node.data.defId)?.defaultWidth)
            XCTAssertNil(node.height)
        }

        let hosts = collect(canvas, CanvasNodeBodyHost.self)
        let editor = try XCTUnwrap(collect(try XCTUnwrap(hosts.first { $0.rootView.content.id == brief.id }), NSTextView.self).first)
        XCTAssertTrue(window.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, characters: "!", charactersIgnoringModifiers: "!",
                                               isARepeat: false, keyCode: 18))
        window.sendEvent(key)
        XCTAssertTrue(editor.string.hasSuffix("!"))
        try await settle(canvas, delay: 350)
        XCTAssertEqual(model.document.nodes.first?.data.params["value"]?.stringValue, editor.string)
        _ = window.makeFirstResponder(canvas)
        try snapshot(canvas, "01-三节点-未运行")

        let body = try XCTUnwrap(hosts.first { $0.rootView.content.id == m1.id })
        XCTAssertEqual(body.rootView.content.generateTitle, "生成本节点")
        let y = body.isFlipped ? body.bounds.maxY - Labs.controlHeight / 2 : body.bounds.minY + Labs.controlHeight / 2
        let location = body.convert(CGPoint(x: body.bounds.maxX - 58, y: y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
        XCTAssertEqual(model.runs.activity, .node(m1.id), "在右下操作栏点击运行")
        for _ in 0..<500 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.runs.outputs[m1.id]?.mock, true)
        XCTAssertEqual(CanvasBodyResult(body.rootView.content.visibleOutput?.result).candidates.count, 2)
        XCTAssertEqual(model.runs.outputs[out.id]?.mock, true)
        canvas.runState = model.runs.statuses
        try await settle(canvas, delay: 350)
        try snapshot(canvas, "02-三节点-回放结果")
    }

    func testNodeMenuSelectsTargetAndOpensCollapsedInspector() async throws {
        let model = CanvasPageModel()
        let other = node("other", "io.brief", x: 40)
        let brief = node("brief", "io.brief", x: 340)
        XCTAssertTrue(model.apply(.addNodes([other, brief])))
        let page = NSHostingView(rootView: CanvasPage(model: model, initialInspector: false, bindWorkspace: false))
        page.sizingOptions = []
        let frame = CGRect(x: -4000, y: -4000, width: 1280, height: 720)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = page
        defer { window.contentView = nil }
        try await settle(page)

        let canvas = try XCTUnwrap(collect(page, GraphCanvasView.self).first)
        let collapsedWidth = canvas.frame.width
        model.select([other.id])
        let original = model.document
        let layout = try XCTUnwrap(canvas.scene.nodeByID[brief.id])
        let item = try XCTUnwrap(canvas.nodeMenu(for: layout).items.first { $0.title == "在属性栏查看" })
        canvas.performNodeMenuItem(item)
        try await settle(page)

        XCTAssertEqual(canvas.selectedNodeIDs, [brief.id])
        XCTAssertEqual(model.selection, [brief.id])
        XCTAssertEqual(collapsedWidth - canvas.frame.width, Labs.cardWidth + Labs.hairlineWidth, accuracy: 1,
                       "已收起的属性栏应重新占据页面右侧")
        XCTAssertEqual(model.document, original, "查看属性不修改草稿")
    }

    private func collect<T: NSView>(_ view: NSView, _ type: T.Type) -> [T] {
        if let target = view as? T { return [target] }
        return view.subviews.flatMap { collect($0, type) }
    }
    private func node(_ id: String, _ def: String, x: CGFloat) -> GraphNode {
        var node = NodeCatalog.makeNode(definitionID: def, position: CGPoint(x: x, y: 46))
        node.id = id
        return node
    }
    private func settle(_ view: NSView, delay: Int = 80) async throws {
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(delay))
        view.layoutSubtreeIfNeeded()
    }
    private func snapshot(_ view: NSView, _ name: String) throws {
        guard let destination = ProcessInfo.processInfo.environment["LABS_PC13_EVIDENCE"] else { return }
        let rect = view.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.width), pixelsHigh: Int(rect.height),
                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                   bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = rect.size
        view.cacheDisplay(in: rect, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: destination).appendingPathComponent("\(name).png"))
    }
}
