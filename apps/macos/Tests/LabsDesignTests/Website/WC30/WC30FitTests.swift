import AppKit
import SwiftUI
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor final class WC30FitTests: XCTestCase {
    func testEntryResizeManualZoomAndStageChange() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let model = f.model
        let host = NSHostingView(rootView: WebsiteArtboard(model: model)
            .coordinateSpace(name: WebsiteCanvasDragSession.coordinateSpace)
            .environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 820, height: 620),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }

        func settle() async throws {
            try await Task.sleep(for: .milliseconds(180))
            host.layoutSubtreeIfNeeded()
        }
        func checkFit() throws {
            let expected = min(CGFloat(model.viewport), host.bounds.width - 2 * Labs.pagePadding)
            XCTAssertEqual(model.zoom * CGFloat(model.viewport), expected, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(model.canvasDrag.blockFrames[f.blockID]).width, expected, accuracy: 1)
        }
        func press(right: CGFloat) throws {
            let y = Labs.radiusM + Labs.controlHeight / 2
            let point = host.convert(CGPoint(x: host.bounds.width - right, y: host.isFlipped ? y : host.bounds.height - y), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
        }

        try await settle()
        try checkFit()
        if let dir = ProcessInfo.processInfo.environment["LABS_WC30_EVIDENCE"] {
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("进入白模.png"))
        }
        window.setContentSize(CGSize(width: 1020, height: 620))
        try await settle()
        try checkFit()
        let fit = model.zoom
        try press(right: 112)
        try await settle()
        XCTAssertEqual(model.zoom, fit + 0.1, accuracy: 0.001)
        window.setContentSize(CGSize(width: 760, height: 620))
        try await settle()
        XCTAssertEqual(model.zoom, fit + 0.1, accuracy: 0.001)
        try press(right: 50)
        try await settle()
        try checkFit()
        try press(right: 112)
        try await settle()
        model.stage = .content
        try await settle()
        try checkFit()
        model.viewport = WebsiteWidths.mobile
        try await settle()
        try checkFit()
        XCTAssertEqual(model.zoom, 1)
        model.viewport = WebsiteWidths.desktop
        try await settle()
        try checkFit()
    }
}
