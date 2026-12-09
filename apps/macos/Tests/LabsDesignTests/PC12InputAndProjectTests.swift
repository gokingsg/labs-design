import AppKit
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户实测（2026-12-09）：新建项目重启后丢失且带「（示例）」；新节点太窄；自动保存打断中文输入法。
@MainActor
final class PC12InputAndProjectTests: XCTestCase {
    private var scratch: URL {
        CanvasDataDirectory.testScratch.appendingPathComponent("pc12-input-\(UUID().uuidString)", isDirectory: true)
    }

    func testCreatedProjectSurvivesRestartWithoutSampleSuffix() throws {
        let folder = scratch
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("projects.json")
        let locations = ProjectLibrary.Locations.scratch(folder)
        let library = ProjectLibrary(locations: locations)
        let store = WorkspaceStore(projects: [], localFile: file)
        store.attach(library)
        let manifest = try library.create(name: "test").manifest
        let reopened = WorkspaceStore(projects: [], localFile: file)
        reopened.attach(ProjectLibrary(locations: locations))
        XCTAssertEqual(reopened.projects.first?.folder, store.projects.first?.folder)
        XCTAssertEqual(reopened.projects.first?.id, manifest.id)
        XCTAssertEqual(canvasProjectLabel(manifest.id, projects: reopened.projects), "test")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "不再创建旧版 projects.json")
    }

    func testPlacedNodesAreWideEnough() {
        let brief = CanvasPageModel.placedNode("io.brief", at: .zero)
        XCTAssertGreaterThanOrEqual(brief.style?.width ?? 0, Double(Labs.nodePlacedMinimumWidth))
        for id in ["M1", "io.style", "design.presentation"] {
            let defaultWidth = NodeCatalog.standard.definition(id)?.defaultWidth ?? 0
            XCTAssertEqual(CanvasPageModel.placedNode(id, at: .zero).style?.width,
                           max(Double(defaultWidth), Double(Labs.nodePlacedMinimumWidth)), "\(id) 本来就宽的不被收窄")
        }
    }

    func testMarkedTextIsNotReportedOrOverwritten() async throws {
        var reported: [String] = []
        @FocusState var focused: Bool
        let field = CanvasIMETextView(text: "", focused: $focused, label: "需求") { reported.append($0) }
        let host = NSHostingView(rootView: field.frame(width: 300, height: 120))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 300, height: 120),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))
        func textViews(_ view: NSView) -> [NSTextView] { (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap(textViews) }
        let text = try XCTUnwrap(textViews(host).first)
        window.makeFirstResponder(text)
        text.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        text.didChangeText()
        XCTAssertTrue(reported.isEmpty, "组字中的拼音不上报、不写进参数")
        text.insertText("中", replacementRange: text.markedRange())
        XCTAssertEqual(reported.last, "中", "确认上屏后才上报")
        text.setMarkedText("wen", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        host.rootView = CanvasIMETextView(text: "中", focused: $focused, label: "需求") { reported.append($0) }.frame(width: 300, height: 120)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(text.hasMarkedText(), "自动保存回写不冲掉正在组字的拼音")
        XCTAssertEqual(text.string, "中wen")
    }
}
