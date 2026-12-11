import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC17DragViewTests: XCTestCase {
    func testBlockDragAndEdgeScroll() async throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        _ = try fixture.basic()
        let ids = model.draft.blocks.map(\.id)
        let first = try XCTUnwrap(ids.first)
        let second = ids[1]
        let session = model.canvasDrag
        let screen = CanvasWindow(fixture)
        defer { screen.close() }
        try await screen.settle()

        let firstFrame = try XCTUnwrap(session.blockFrames[first])
        let secondFrame = try XCTUnwrap(session.blockFrames[second])
        XCTAssertEqual(firstFrame.width, 1440 * model.zoom, accuracy: 1, "命中框使用缩放后的宽度")
        let start = CGPoint(x: firstFrame.midX, y: firstFrame.midY)
        let end = CGPoint(x: start.x, y: (secondFrame.midY + secondFrame.maxY) / 2)
        XCTAssertTrue(session.viewport.contains(end))
        try screen.mouse(.leftMouseDown, start)
        try screen.mouse(.leftMouseDragged, CGPoint(x: start.x, y: start.y + 12))
        try screen.mouse(.leftMouseDragged, end)
        try await screen.settle()
        XCTAssertEqual(session.payload, .block(first))
        XCTAssertEqual(session.insertionIndex, 2)
        XCTAssertEqual(model.draft.blocks.map(\.id), ids, "放手前不修改草稿")
        try screen.snapshot("01-区块排序")
        try screen.mouse(.leftMouseUp, end)
        try await screen.settle()
        XCTAssertEqual(model.draft.blocks.prefix(2).map(\.id), [second, first])
        XCTAssertNil(session.payload)
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.id), ids)

        // 静止指针停在下边缘，滚动容器位移后要重新计算命中框和插入位。
        try await screen.settle()
        let startFrame = try XCTUnwrap(session.blockFrames[first])
        let edgeStart = CGPoint(x: startFrame.midX, y: startFrame.midY)
        let edge = CGPoint(x: edgeStart.x, y: session.viewport.maxY - 4)
        try screen.mouse(.leftMouseDown, edgeStart)
        try screen.mouse(.leftMouseDragged, CGPoint(x: edgeStart.x, y: edgeStart.y + 12))
        try screen.mouse(.leftMouseDragged, edge)
        try await screen.settle(.milliseconds(550))
        XCTAssertLessThan(try XCTUnwrap(session.blockFrames[first]).minY, startFrame.minY - 40)
        XCTAssertGreaterThan(try XCTUnwrap(session.insertionIndex), 2)
        try screen.mouse(.leftMouseUp, CGPoint(x: edge.x, y: session.viewport.maxY + 10))
        try await screen.settle()
        XCTAssertEqual(model.draft.blocks.map(\.id), ids, "画板外松手取消")
        XCTAssertNil(session.payload)

        let visible = try XCTUnwrap(ids.first { id in
            (session.blockFrames[id]?.intersection(session.viewport).height ?? 0) > 50
        })
        let frame = try XCTUnwrap(session.blockFrames[visible]).intersection(session.viewport)
        let click = CGPoint(x: frame.maxX - Labs.gridGap, y: frame.midY)
        try screen.mouse(.leftMouseDown, click)
        try screen.mouse(.leftMouseUp, click)
        try await screen.settle()
        XCTAssertEqual(model.selection.block, visible, "轻点区块仍然选中，不启动拖动")
        XCTAssertNil(session.payload)
    }

    func testPresetDragAndClick() async throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        _ = try fixture.basic()
        model.drawer = .blocks
        let ids = model.draft.blocks.map(\.id)
        let session = model.canvasDrag
        let screen = CanvasWindow(fixture)
        defer { screen.close() }
        try await screen.settle()

        let secondFrame = try XCTUnwrap(session.blockFrames[ids[1]])
        let card = CGPoint(x: session.drawer.maxX - Labs.canvasPanelWidth / 2, y: 205)
        let end = CGPoint(x: secondFrame.midX, y: (secondFrame.midY + secondFrame.maxY) / 2)
        try screen.mouse(.leftMouseDown, card)
        try screen.mouse(.leftMouseDragged, CGPoint(x: card.x + 16, y: card.y))
        try screen.mouse(.leftMouseDragged, end)
        try await screen.settle()
        guard case .preset(let preset) = session.payload else { return XCTFail("模块卡片没有启动拖动") }
        XCTAssertEqual(session.insertionIndex, 2)
        XCTAssertEqual(model.draft.blocks.map(\.id), ids)
        try screen.snapshot("02-模块拖入")
        try screen.mouse(.leftMouseUp, end)
        try await screen.settle()
        XCTAssertNil(session.payload)
        XCTAssertEqual(model.draft.blocks.count, ids.count + 1)
        XCTAssertEqual(model.draft.blocks[2].preset, preset)
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.id), ids)

        try screen.mouse(.leftMouseDown, card)
        try screen.mouse(.leftMouseUp, card)
        try await screen.settle()
        XCTAssertEqual(model.draft.blocks.count, ids.count + 1, "模板仍然支持单击插入")
        XCTAssertEqual(model.selectedBlock?.preset, preset)
        XCTAssertNil(session.payload)
    }

    func testPresetDropOnEmptyStartPageAndCancelOverDrawer() async throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        model.drawer = .blocks
        let session = model.canvasDrag
        let screen = CanvasWindow(fixture)
        defer { screen.close() }
        try await screen.settle()
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))

        let card = CGPoint(x: session.drawer.maxX - Labs.canvasPanelWidth / 2, y: 205)
        let board = CGPoint(x: session.viewport.midX, y: session.viewport.midY)
        for end in [card, board] {
            try screen.mouse(.leftMouseDown, card)
            try screen.mouse(.leftMouseDragged, CGPoint(x: card.x + 16, y: card.y))
            try screen.mouse(.leftMouseDragged, board)
            try await screen.settle()
            XCTAssertEqual(session.insertionIndex, 0)
            if end == card {
                try screen.mouse(.leftMouseDragged, card)
                try await screen.settle()
                XCTAssertNil(session.insertionIndex)
            }
            try screen.mouse(.leftMouseUp, end)
            try await screen.settle()
            XCTAssertNil(session.payload)
            XCTAssertEqual(model.draft.blocks.count, end == card ? 0 : 1)
        }
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)
    }
}

/// 事件只发给测试窗口，不控制桌面指针，不使用辅助功能或系统拖放板。
@MainActor
private final class CanvasWindow {
    private let window: NSWindow
    private let host: NSView
    private let size = CGSize(width: 1600, height: 1000)

    init(_ fixture: WC05Fixture) {
        _ = NSApplication.shared
        let view = WebsiteCanvasPage(model: fixture.model, library: fixture.library, projectID: fixture.project.id,
                                     drawer: { AnyView(WebsiteDrawer(model: $0)) })
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        host = NSHostingView(rootView: view)
        window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    func settle(_ time: Duration = .milliseconds(120)) async throws {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: time)
        host.layoutSubtreeIfNeeded()
    }

    func mouse(_ type: NSEvent.EventType, _ location: CGPoint) throws {
        let workspaceTop = Labs.titlebarInset + Labs.toolbarHeight + Labs.listRowHeight
        let position = CGPoint(x: location.x, y: size.height - workspaceTop - location.y)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: position, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
        window.sendEvent(event)
    }

    func snapshot(_ name: String) throws {
        let shot = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: shot)
        XCTAssertEqual(shot.size, size)
        if let path = ProcessInfo.processInfo.environment["LABS_WC17_EVIDENCE"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let png = try XCTUnwrap(shot.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
