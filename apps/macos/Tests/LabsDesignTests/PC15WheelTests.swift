import AppKit
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign
@testable import LabsGraphCanvas

@MainActor
final class PC15WheelTests: XCTestCase {
    private final class Host: GraphCanvasDelegate {
        let body: NSView
        init(body: NSView) { self.body = body }
        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {}
        func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? { body }
    }

    private func fixture(body: NSView) -> (NSWindow, GraphCanvasView, Host) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 850, height: 550),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let node = NodeCatalog.makeNode(definitionID: "io.brief", position: CGPoint(x: 200, y: 100))
        let canvas = GraphCanvasView(document: GraphDocument(nodes: [node]), registry: NodeCatalog.standard)
        window.contentView = canvas
        let host = Host(body: body)
        canvas.delegate = host
        window.displayIfNeeded()
        canvas.layoutSubtreeIfNeeded()
        body.layoutSubtreeIfNeeded()
        return (window, canvas, host)
    }

    private func wheel(at point: CGPoint, in view: NSView, phased: Bool) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -30, wheel2: 0, wheel3: 0))
        if phased { cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) } // CGScrollPhase.changed
        let location = view.convert(point, to: nil)
        cg.location = CGPoint(x: location.x, y: (NSScreen.screens.first?.frame.height ?? 0) - location.y)
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(event.locationInWindow, location)
        XCTAssertTrue(event.hasPreciseScrollingDeltas)
        if phased { XCTAssertEqual(event.phase, .changed) }
        return event
    }

    func testMountedTextScrollRoutesShortContentToCanvasAndKeepsOverflowAtBoundary() throws {
        let scroll = NSTextView.scrollableTextView()
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none
        let (window, canvas, host) = fixture(body: CanvasScaledHostingView(ProbeScroll(scroll: scroll)))
        defer { window.contentView = nil; withExtendedLifetime(host) {} }
        let text = try XCTUnwrap(scroll.documentView as? NSTextView)
        func center() -> CGPoint { scroll.convert(CGPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: canvas) }
        text.string = "短文本"
        XCTAssertTrue(canvas.hitTest(canvas.convert(center(), to: canvas.superview)) === text)
        XCTAssertEqual(canvas.nodeGestureRoute(at: center(), type: .scrollWheel), .canvas)
        XCTAssertEqual(canvas.nodeGestureRoute(at: center(), type: .magnify), .canvas)
        let before = canvas.viewport
        let gesture = try wheel(at: center(), in: canvas, phased: true)
        XCTAssertTrue(canvas.routeNodeGesture(gesture), "调用正常派发之前的同一个事件入口")
        XCTAssertEqual(canvas.viewport.y, before.y + gesture.scrollingDeltaY, accuracy: 0.001)
        XCTAssertEqual(canvas.viewport.zoom, before.zoom)
        XCTAssertEqual(scroll.contentView.bounds.origin, .zero)

        text.string = String(repeating: "测试滚动\n", count: 100)
        text.layoutManager?.ensureLayout(for: try XCTUnwrap(text.textContainer))
        XCTAssertEqual(canvas.nodeGestureRoute(at: center(), type: .scrollWheel), .nativeScroll)
        XCTAssertEqual(canvas.nodeGestureRoute(at: center(), type: .magnify), .canvas)
        let overflowing = try wheel(at: center(), in: canvas, phased: false)
        let panned = canvas.viewport
        XCTAssertFalse(canvas.routeNodeGesture(overflowing))
        // 离屏窗口不能稳定派发触控板阶段事件；无阶段的合成滚轮直接给真实命中的响应者。
        text.scrollWheel(with: overflowing)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)
        XCTAssertEqual(canvas.viewport, panned)
        let bottom = scroll.contentView.documentRect.maxY - scroll.contentView.bounds.height
        scroll.contentView.scroll(to: CGPoint(x: 0, y: bottom))
        let boundary = try wheel(at: center(), in: canvas, phased: false)
        XCTAssertFalse(canvas.routeNodeGesture(boundary))
        text.scrollWheel(with: boundary)
        XCTAssertEqual(scroll.contentView.bounds.minY, bottom, accuracy: 0.001)
        canvas.scrollWheel(with: boundary) // 如果原生视图沿响应链上交，也不能平移或缩放。
        XCTAssertEqual(canvas.viewport, panned)
        XCTAssertEqual(canvas.nodeGestureRoute(at: CGPoint(x: 100, y: 100), type: .magnify), .outsideBody)
    }

    func testMountedSwiftUIScrollViewRoutesByActualOverflow() {
        for (rows, expected): (Int, GraphCanvasView.NodeGestureRoute) in [(1, .canvas), (40, .nativeScroll)] {
            let body = CanvasScaledHostingView(ScrollView {
                VStack { ForEach(0..<rows, id: \.self) { _ in Text("节点内容") } }
                .frame(maxWidth: .infinity)
            })
            let (window, canvas, host) = fixture(body: body)
            defer { window.contentView = nil; withExtendedLifetime(host) {} }
            let point = body.convert(CGPoint(x: body.bounds.midX, y: body.bounds.midY), to: canvas)
            XCTAssertEqual(canvas.nodeGestureRoute(at: point, type: .scrollWheel), expected)
            XCTAssertEqual(canvas.nodeGestureRoute(at: point, type: .magnify), .canvas)
        }
    }
}

private struct ProbeScroll: NSViewRepresentable {
    let scroll: NSScrollView
    func makeNSView(context: Context) -> NSScrollView { scroll }
    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
