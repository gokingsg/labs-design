import AppKit
import XCTest
import LabsGraphCore
@testable import LabsGraphCanvas

@MainActor
final class CanvasRenderTests: XCTestCase {
    func testHoverAndSelectionFramesStaySingleAndFullColor() throws {
        let def = NodeDefinition(id: "fixture", title: "测试节点", group: "验收", executor: .local)
        let nodes = [GraphNode(id: "a", position: CGPoint(x: 32, y: 32), data: NodeData(defId: def.id)),
                     GraphNode(id: "b", position: CGPoint(x: 284, y: 32), data: NodeData(defId: def.id))]
        var theme = GraphCanvasTheme()
        theme.nodeLineWidth = 2
        theme.selectedNodeLineWidth = 4
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes), registry: StaticNodeRegistry([def]), theme: theme)
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 528, height: 208), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.colorSpace = .sRGB
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let a = CGPoint(x: 120, y: 74), b = CGPoint(x: 412, y: 74), outside = CGPoint(x: 260, y: 182)
        // 用同一窗口的实色校准，避免把 WindowServer 的色彩空间转换当成动画变暗。
        let palette = MotionPalette(colors: [view.theme.nodeFill, view.theme.ink, view.theme.hoverStroke])
        view.addSubview(palette)
        let reference = try capture(view)
        let paper = pixel(reference, x: 8, y: 8)
        let ink = pixel(reference, x: 16, y: 8)
        let hover = pixel(reference, x: 24, y: 8)
        XCTAssertEqual(Set([paper, ink, hover]).count, 3)
        let rowY: CGFloat = 132  // 穿过两张卡的描边，避开文字、端口、圆角。

        func sample(_ name: String) throws -> [UInt32] {
            let rep = try capture(view)
            if ProcessInfo.processInfo.environment["LABS_PC02_MOTION"] == "1" { try export(rep, name: name) }
            return (0..<Int(view.bounds.width)).map { pixel(rep, x: CGFloat($0), y: rowY) }
        }
        func assertFrames(_ name: String, color: UInt32, centers: [Int], count: Int = 10) throws {
            let stable = try sample("\(name)-00")
            for index in 1...count {
                RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 60))
                view.displayIfNeeded()
                let pixels = try sample(String(format: "%@-%02d", name, index))
                XCTAssertTrue(stable == pixels, "\(name) 第 \(index) 帧描边变暗、残留或重影")
                XCTAssertEqual(pixels[120], paper)
                XCTAssertEqual(pixels[412], paper)
                let strokes = runs(pixels, matching: color)
                XCTAssertEqual(strokes.count, centers.count, "\(name) 第 \(index) 帧的描边数量不对：\(centers.map { String(pixels[$0], radix: 16) })，期望 \(String(color, radix: 16))")
                for (stroke, x) in zip(strokes, centers) { XCTAssertTrue(stroke.contains(x), "\(name) 的描边位置不对") }
            }
        }
        view.mouseMoved(with: try mouse(.mouseMoved, at: a, in: view))
        XCTAssertEqual(view.hoveredItem, .node("a"))
        try assertFrames("悬停入", color: hover, centers: [32, 240])
        let exit = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: view.convert(outside, to: nil),
                                                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        view.mouseExited(with: exit)
        XCTAssertNil(view.hoveredItem)
        try assertFrames("悬停出", color: hover, centers: [])
        view.mouseDown(with: try mouse(.leftMouseDown, at: a, in: view))
        try assertFrames("选中甲", color: ink, centers: [32, 240])
        view.mouseDown(with: try mouse(.leftMouseDown, at: b, in: view))
        try assertFrames("切换乙", color: ink, centers: [284, 492])
    }

    func testPartialRenderRestoresOldStrokeAndLeavesOutsideUntouched() throws {
        let view = fixtureCanvas()
        let ctx = try context(for: view, scale: 1)
        view.setSelection(nodes: ["alpha"])
        view.render(view.bounds, in: ctx)
        let alpha = try XCTUnwrap(view.scene.nodeByID["alpha"])
        let dirty = view.viewRect(fromCanvas: alpha.paintBounds).integral.insetBy(dx: -1, dy: -1)
        let selected = bytes(ctx)
        view.setSelection(nodes: ["local"])
        view.render(dirty, in: ctx)
        let partial = bytes(ctx)
        XCTAssertNotEqual(partial, selected)
        view.setSelection(nodes: [])
        view.render(view.bounds, in: ctx)
        XCTAssertEqual(partial, bytes(ctx), "局部刷新应还原旧边框，但不提前绘制脏区外的新选中节点")
    }

    func testOffscreenSnapshotsCoverAllPortColorsAndStates() throws {
        let view = fixtureCanvas()
        XCTAssertEqual(Set(view.scene.nodes.flatMap { $0.ports.map(\.id.type) }), Set(PortType.allCases).subtracting([.extra]), "附加端口另有测试")
        view.setSelection(nodes: ["alpha"])
        let draws = try capture(view)
        // 取外侧圆环的中线，避开圆心的星号或内孔以及圆周抗锯齿。
        let sampleRadius = view.theme.portRadius - view.theme.portBorderWidth / 2
        for node in view.scene.nodes where node.executor != .unavailable {
            for port in node.ports {
                let dx = port.id.direction == .input ? -sampleRadius : sampleRadius
                let point = view.viewPoint(fromCanvas: CGPoint(x: port.center.x + dx, y: port.center.y))
                XCTAssertTrue(colorsMatch(pixel(draws, x: point.x, y: point.y), rgb(try XCTUnwrap(view.theme.portColors[port.id.type]))),
                              "端口 \(port.id.name) 的颜色不对")
            }
        }
        try export(draws, name: "01-原尺寸-选中与端口")
        view.setSelection(nodes: [], edge: "alpha-local")
        view.setFrameSize(CGSize(width: 390, height: 285))
        view.document.viewport = Viewport(x: 22, y: 25, zoom: 0.5)
        try export(capture(view), name: "02-半尺寸-选中连线")
        view.setFrameSize(CGSize(width: 1250, height: 440))
        view.document.viewport = Viewport(x: -100, y: -580, zoom: 2)
        let grayPort = try XCTUnwrap(view.portCenter(nodeID: "concept", direction: .input, name: "图像"))
        view.updateHover(at: view.viewPoint(fromCanvas: grayPort))
        try export(capture(view), name: "03-双倍-未接入与旁路")
    }

    func testPanZoomRenderBudgetFor100Nodes150Edges() throws {
        let ports = [PortSpec(name: "图像", type: .image), PortSpec(name: "提示词", type: .text)]
        let def = NodeDefinition(id: "fixture", title: "示例图像处理", group: "验收", summary: "仅供绘制基准，未执行",
                                 inputs: ports, outputs: ports, executor: .alpha(role: "fixture"))
        let nodes = (0..<100).map { i in
            GraphNode(id: "\(i)", position: CGPoint(x: (i % 10) * 245, y: (i / 10) * 164), data: NodeData(defId: def.id))
        }
        let pairs = (0..<100).compactMap { i in i % 10 == 9 ? nil : (i, i + 1) }
                  + (0..<90).filter { $0 % 3 != 2 }.map { ($0, $0 + 10) }
        let edges = pairs.enumerated().map { i, pair in
            GraphEdge(id: "e\(i)", source: "\(pair.0)", sourceHandle: ports[i % 2].name,
                      target: "\(pair.1)", targetHandle: ports[i % 2].name)
        }
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes, edges: edges), registry: StaticNodeRegistry([def]))
        view.frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        view.runState = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset.isMultiple(of: 4) ? .running : .done) })
        XCTAssertEqual(view.scene.nodes.count, 100)
        XCTAssertEqual(view.scene.edges.count, 150)
        let ctx = try context(for: view, scale: 2)
        var cpuDraw: [Double] = [], cpuFrame: [Double] = []
        let frames = 120
        // 先预热 Core Text、Quartz，再沿同一锚点缩放（0.25–2），叠加两轴平移。
        view.setZoom(0.25, anchor: .zero)
        for _ in 0..<10 { view.render(view.bounds, in: ctx); ctx.flush() }
        for i in 0..<frames {
            let t = Double(i) / Double(frames - 1)
            let zoom = 0.25 + 1.75 * (1 - cos(2 * .pi * t)) / 2
            let start = DispatchTime.now().uptimeNanoseconds
            view.pan(by: CGPoint(x: -3.5 * sin(2 * .pi * t), y: -2.5 * cos(2 * .pi * t)))
            view.setZoom(zoom, anchor: CGPoint(x: 430, y: 270))
            let drawStart = DispatchTime.now().uptimeNanoseconds
            view.render(view.bounds, in: ctx)
            ctx.flush()
            let end = DispatchTime.now().uptimeNanoseconds
            cpuFrame.append(Double(end - start) / 1_000_000)
            cpuDraw.append(Double(end - drawStart) / 1_000_000)
        }
        let mean = cpuDraw.reduce(0, +) / Double(frames)
        let sorted = cpuDraw.sorted()
        let p95 = sorted[Int(ceil(0.95 * Double(frames))) - 1]
        let result = String(format: "PC02 100 节点 / 150 连线 / 1280×800 pt @2x / %d 帧；绘制平均 %.3f ms，P95 %.3f ms，最大 %.3f ms；视口更新加绘制平均 %.3f ms",
                            frames, mean, p95, sorted.last ?? 0, cpuFrame.reduce(0, +) / Double(frames))
        print(result)
        if let directory = evidenceDirectory {
            let rows = zip(cpuDraw, cpuFrame).enumerated().map { i, value in String(format: "%d,%.3f,%.3f", i + 1, value.0, value.1) }
            let data = (["# \(result)", "帧,绘制毫秒,更新与绘制毫秒"] + rows).joined(separator: "\n") + "\n"
            try data.write(to: directory.appendingPathComponent("逐帧性能.csv"), atomically: true, encoding: .utf8)
        }
        XCTAssertLessThan(mean, 16.7, result)
    }

    private func fixtureCanvas() -> GraphCanvasView {
        let left: [(String, PortType)] = [("需求", .brief), ("提示词", .text), ("图像", .image), ("图层", .layers),
                                          ("遮罩", .mask), ("区域", .regions), ("报告", .report)]
        let right: [(String, PortType)] = [("资产", .assets), ("配置", .config), ("文件", .file), ("任意", .any),
                                           ("品牌色板", .palette), ("演示文稿", .presentation), ("演示样式", .slideStyle)]
        func specs(_ list: [(String, PortType)]) -> [PortSpec] { list.map { PortSpec(name: $0.0, type: $0.1) } }
        let alpha = NodeDefinition(id: "alpha", title: "示例 · 类型化输入与输出", group: "验收", summary: "离屏样例，不是执行结果",
                                   inputs: specs(left), outputs: specs(right), executor: .alpha(role: "fixture"))
        let local = NodeDefinition(id: "local", title: "示例 · 本地整理", group: "验收", summary: "离屏样例，不是执行结果",
                                   inputs: specs([right[2], right[4]]), outputs: specs([left[2]]), executor: .local)
        let concept = NodeDefinition(id: "concept", title: "示例 · 概念能力", group: "验收", summary: "未开放运行或连接",
                                     inputs: specs([left[2]]), outputs: specs([left[3]]), executor: .unavailable)
        let nodes = [GraphNode(id: "alpha", position: CGPoint(x: 44, y: 48), width: 248, height: 245, data: NodeData(defId: alpha.id)),
                     GraphNode(id: "local", position: CGPoint(x: 415, y: 76), width: 225, height: 146, data: NodeData(defId: local.id)),
                     GraphNode(id: "bypass", position: CGPoint(x: 72, y: 345), width: 225, height: 146, data: NodeData(defId: local.id, bypass: true)),
                     GraphNode(id: "concept", position: CGPoint(x: 412, y: 330), width: 228, height: 146, data: NodeData(defId: concept.id))]
        let edges = [GraphEdge(id: "alpha-local", source: "alpha", sourceHandle: "文件", target: "local", targetHandle: "文件"),
                     GraphEdge(id: "alpha-bypass", source: "alpha", sourceHandle: "品牌色板", target: "bypass", targetHandle: "品牌色板")]
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes, edges: edges), registry: StaticNodeRegistry([alpha, local, concept]))
        view.frame = CGRect(x: 0, y: 0, width: 720, height: 540)
        view.runState = ["alpha": .done, "local": .done]
        return view
    }

    private var evidenceDirectory: URL? {
        ProcessInfo.processInfo.environment["LABS_PC02_EVIDENCE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func context(for view: GraphCanvasView, scale: CGFloat) throws -> CGContext {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: Int(view.bounds.width * scale), height: Int(view.bounds.height * scale),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.translateBy(x: 0, y: view.bounds.height * scale)
        ctx.scaleBy(x: scale, y: -scale)
        return ctx
    }

    private func bytes(_ context: CGContext) -> Data {
        Data(bytes: context.data!, count: context.height * context.bytesPerRow)
    }

    private func capture(_ view: GraphCanvasView) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private func export(_ rep: NSBitmapImageRep, name: String) throws {
        guard let directory = evidenceDirectory else { return }
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }

    private func pixel(_ rep: NSBitmapImageRep, x: CGFloat, y: CGFloat) -> UInt32 {
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        guard let color = rep.colorAt(x: Int(x * scale), y: Int(y * scale)) else { return 0 }
        return rgb(color)
    }

    private func rgb(_ color: NSColor) -> UInt32 {
        guard let c = color.usingColorSpace(.sRGB) else { return 0 }
        return (UInt32((c.redComponent * 255).rounded()) << 16) | (UInt32((c.greenComponent * 255).rounded()) << 8) | UInt32((c.blueComponent * 255).rounded())
    }

    // 截图走显示色彩配置再换回 sRGB，允许每通道量化误差 2。跨帧比较仍要求逐像素完全一致。
    private func colorsMatch(_ a: UInt32, _ b: UInt32) -> Bool {
        [0, 8, 16].allSatisfy { shift in abs(Int((a >> shift) & 255) - Int((b >> shift) & 255)) <= 2 }
    }

    private func runs(_ values: [UInt32], matching color: UInt32) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var begin: Int?
        for (i, value) in (values + [~color]).enumerated() {
            if colorsMatch(value, color) { begin = begin ?? i }
            else if let start = begin { result.append(start..<i); begin = nil }
        }
        return result
    }
}

private final class MotionPalette: NSView {
    private let colors: [NSColor]
    init(colors: [NSColor]) {
        self.colors = colors
        super.init(frame: CGRect(x: 4, y: 4, width: 24, height: 8))
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        for (i, color) in colors.enumerated() {
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: i * 8, y: 0, width: 8, height: 8))
        }
    }
}
