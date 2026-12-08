import XCTest
import SwiftUI
import AppKit
@testable import LabsDesign

// 逐帧采样：在屏幕外窗口里触发真实动画，按 35 ms 间隔截帧，检查像素。
// 设置环境变量 LABS_MOTION_FRAMES=<目录> 时把每一帧另存为 PNG 供人工查看。
@MainActor
final class MotionFrameTests: XCTestCase {
    final class Box: ObservableObject {
        @Published var selection = "全部"
    }

    private struct FilterHarness: View {
        @ObservedObject var box: Box
        var body: some View {
            LabsFilterBar(items: ["全部", "动效", "组件"], selection: $box.selection)
                .padding(10).frame(width: 320, height: 52, alignment: .leading).background(Labs.paper)
        }
    }

    private struct SegmentHarness: View {
        @ObservedObject var box: Box
        var body: some View {
            LabsSegmented(items: ["全部", "动效", "组件"], label: { $0 }, selection: $box.selection)
                .padding(10).frame(width: 320, height: 52, alignment: .leading).background(Labs.paper)
        }
    }

    // MARK: 滑块

    func testFilterBarIndicatorSlidesAsOneSolidShape() throws {
        try assertSingleSlidingShape(name: "filter", sampleY: 13, isShape: { $0.distance(to: RGB(0xF1EFEB)) < 6 }) { FilterHarness(box: $0) }
    }

    func testSegmentedThumbSlidesAsOneSolidShape() throws {
        // 分段底板为白色，轨道为暖灰：在轨道上找白色连续段。
        try assertSingleSlidingShape(name: "segment", sampleY: 18, isShape: { $0.distance(to: RGB(0xFFFFFF)) < 6 }, insideTrack: true) { SegmentHarness(box: $0) }
    }

    private func assertSingleSlidingShape<V: View>(name: String, sampleY: CGFloat, isShape: (RGB) -> Bool,
                                                   insideTrack: Bool = false, make: (Box) -> V) throws {
        let box = Box()
        let (window, host) = present(make(box), size: CGSize(width: 320, height: 52))
        defer { window.orderOut(nil) }
        spin(0.4)
        let before = try runs(in: capture(host, name: "\(name)-start"), y: sampleY, isShape: isShape, insideTrack: insideTrack)
        XCTAssertEqual(before.count, 1, "起始帧应只有一个底块")
        box.selection = "组件"
        var centers: [CGFloat] = []
        for index in 0..<16 {
            spin(0.035)
            let found = try runs(in: capture(host, name: "\(name)-\(index)"), y: sampleY, isShape: isShape, insideTrack: insideTrack)
            XCTAssertEqual(found.count, 1, "第 \(index) 帧出现 \(found.count) 个底块（应始终只有一个、颜色完整）")
            if let run = found.first { centers.append(run.center) }
        }
        spin(0.4)
        let after = try runs(in: capture(host, name: "\(name)-end"), y: sampleY, isShape: isShape, insideTrack: insideTrack)
        XCTAssertEqual(after.count, 1)
        let start = try XCTUnwrap(before.first?.center), end = try XCTUnwrap(after.first?.center)
        XCTAssertGreaterThan(end, start + 40, "应移动到第三项")
        let between = centers.filter { $0 > start + 4 && $0 < end - 4 }
        XCTAssertGreaterThanOrEqual(between.count, 2, "中间帧应位于两项之间（连续移动），实际中心：\(centers)")
        for (a, b) in zip(centers, centers.dropFirst()) { XCTAssertGreaterThanOrEqual(b, a - 1, "移动应单向：\(centers)") }
    }

    // 侧栏悬停闪烁只在真实窗口的悬停动画里出现，离屏切换选中态复现不出来，
    // 因此不在这里放侧栏用例；复现方法见 docs/evidence/T44/验收.md（HoverProbe）。

    // MARK: 工具

    private func present<V: View>(_ view: V, size: CGSize) -> (NSWindow, NSView) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        return (window, host)
    }

    private func spin(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private func capture(_ view: NSView, name: String) throws -> Frame {
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        if let dir = ProcessInfo.processInfo.environment["LABS_MOTION_FRAMES"], let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        return Frame(rep: rep, scale: CGFloat(rep.pixelsWide) / view.bounds.width)
    }

    private struct Run { var start: CGFloat; var end: CGFloat; var center: CGFloat { (start + end) / 2 } }

    private func runs(in frame: Frame, y: CGFloat, isShape: (RGB) -> Bool, insideTrack: Bool) throws -> [Run] {
        var result: [Run] = []
        var open: CGFloat?
        let width = CGFloat(frame.rep.pixelsWide) / frame.scale
        var x: CGFloat = insideTrack ? 13 : 0
        let limit = insideTrack ? 155 : width  // 分段轨道约 10–162 pt
        while x < limit {
            let hit = isShape(frame.pixel(at: CGPoint(x: x, y: y)))
            if hit, open == nil { open = x }
            if !hit, let s = open { if x - s > 3 { result.append(Run(start: s, end: x)) }; open = nil }
            x += 0.5
        }
        if let s = open, limit - s > 3 { result.append(Run(start: s, end: limit)) }
        return result
    }
}

struct RGB {
    var r: Double, g: Double, b: Double
    init(_ hex: UInt32) { r = Double((hex >> 16) & 255); g = Double((hex >> 8) & 255); b = Double(hex & 255) }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    func distance(to other: RGB) -> Double { max(abs(r - other.r), abs(g - other.g), abs(b - other.b)) }
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

struct Frame {
    var rep: NSBitmapImageRep
    var scale: CGFloat
    func pixel(at point: CGPoint) -> RGB {
        let x = min(max(Int(point.x * scale), 0), rep.pixelsWide - 1)
        let y = min(max(Int(point.y * scale), 0), rep.pixelsHigh - 1)
        guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return RGB(r: 0, g: 0, b: 0) }
        return RGB(r: Double(color.redComponent * 255), g: Double(color.greenComponent * 255), b: Double(color.blueComponent * 255))
    }
}
