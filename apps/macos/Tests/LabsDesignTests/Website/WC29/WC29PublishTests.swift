import AppKit
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor final class WC29PublishTests: XCTestCase {
    private func click(_ window: NSWindow, right: CGFloat, top: CGFloat) throws {
        let view = try XCTUnwrap(window.contentView)
        let size = view.bounds.size
        let offset = CGPoint(x: right, y: top)
        let location = view.convert(CGPoint(x: size.width - offset.x, y: view.isFlipped ? offset.y : size.height - offset.y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw WebsiteError("等待窗口状态超时")
    }

    private func capture(_ window: NSWindow, _ name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["LABS_WC29_EVIDENCE"] else { return }
        let view = try XCTUnwrap(window.contentView)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testPublishFromDesignThenSaveCloseReopenAndExport() async throws {
        let f = try WC07Fixture(includeWarning: false)
        defer { f.dispose() }
        let store = f.store
        let model = WebsiteCanvasModel(store: store, pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                       exporter: WebsiteExporter(store: store))
        model.open(f.project)
        defer { model.close() }
        model.stage = .design
        model.select(block: f.blockID)
        let selection = model.selection
        let before = model.draft
        let library = ProjectLibrary(locations: nil)
        let page = WebsitePageHost.page(model: model, library: library, projectID: f.project.id)
            .environmentObject(library).environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1280, height: 800),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
            window.contentView = nil
        }
        try await Task.sleep(for: .milliseconds(600))
        try capture(window, "设计页")
        for saving in [true, false] {
            try click(window, right: Labs.pagePadding + 24, top: Labs.titlebarInset + Labs.toolbarHeight / 2)
            try await waitFor { window.attachedSheet != nil }
            try await Task.sleep(for: .milliseconds(450))
            let sheet = try XCTUnwrap(window.attachedSheet)
            print("窗口尺寸", sheet.frame.size)
            XCTAssertGreaterThanOrEqual(sheet.frame.width, Labs.sheetWidth)
            XCTAssertGreaterThanOrEqual(sheet.frame.height, Labs.settingsHeight)
            XCTAssertEqual(model.stage, .design)
            try capture(sheet, saving ? "尚未保存" : "发布")
            try click(sheet, right: 70, top: Labs.toolbarHeight / 2)
            if saving {
                try await waitFor { model.currentVersion != nil }
                XCTAssertTrue(try XCTUnwrap(model.currentVersion).exportable)
            } else {
                try await waitFor { !model.exports.isEmpty }
                let zip = try XCTUnwrap(model.exports.first?.file)
                XCTAssertTrue(zip.hasSuffix(".zip"))
                XCTAssertTrue(FileManager.default.fileExists(atPath: f.project.root.appendingPathComponent(zip).path))
            }
            try await Task.sleep(for: .milliseconds(300))
            try click(sheet, right: 158, top: Labs.toolbarHeight / 2)
            try await waitFor { window.attachedSheet == nil }
            XCTAssertEqual(model.selection, selection)
            XCTAssertEqual(model.draft, before)
            XCTAssertEqual(model.stage, .design)
        }
    }
}
