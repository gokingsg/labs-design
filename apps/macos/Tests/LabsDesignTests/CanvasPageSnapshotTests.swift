import AppKit
import LabsGraphCanvas
import LabsGraphCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasPageSnapshotTests: XCTestCase {
    func testOffscreenPageAtBothWidths() throws {
        _ = NSApplication.shared
        let template = try XCTUnwrap(GraphTemplates.template("labs-kv"))
        for width in [1280, 980] {
            try render(width, state: "空画布") { model, view in
                XCTAssertTrue(model.document.nodes.isEmpty)
                XCTAssertGreaterThan(view.bounds.width, 700, "空画布应保留足够工作面积")
            }
            try render(width, state: "模板与属性", inspector: true) { model, view in
                model.insertTemplate(template)
                let selectedDefinition = width == 1280 ? "M1" : "io.brief"
                let selected = try XCTUnwrap(model.document.nodes.first { $0.data.defId == selectedDefinition })
                view.setSelection(nodes: [selected.id])
                XCTAssertEqual(model.selection, [selected.id])
                XCTAssertEqual(view.document.edges.count, 3)
                if width == 980 { XCTAssertGreaterThan(view.bounds.width, 700, "窄宽属性栏不得改变画布宽度") }
            }
            try render(width, state: "搜索与未接入", search: "M3") { model, _ in
                XCTAssertTrue(model.document.nodes.isEmpty)
            }
        }
    }

    func testPageAndPanelsUseTokens() throws {
        let graph = Self.repo.appendingPathComponent("apps/macos/Sources/LabsDesign/Graph")
        let panels = graph.appendingPathComponent("Panels")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: panels, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            + [graph.appendingPathComponent("CanvasPage.swift")]
        XCTAssertGreaterThan(files.count, 1)
        let patterns = [
            #"\b(?:NS|CG|UI)?Color\s*\(\s*(?:\.[a-zA-Z0-9]+\s*,\s*)?(?:hex|red|srgbRed|deviceRed|calibratedRed|white|hue|gray|displayP3Red|cyan|patternImage)\s*:"#,
            #"\b(?:NS|CG|UI)?Color\s*\.\s*(?:white|black|gray|red|blue|green|orange|yellow|purple|primary|secondary)\b"#,
            #"\bLabs\.font\s*\(\s*\d"#,
            #"\b(?:Font\s*)?\.system\s*\(\s*size\s*:|\bNSFont\s*\.\s*systemFont\s*\("#,
            #"(?:cornerRadius|radius)\s*:\s*\d|\.cornerRadius\s*\(\s*\d"#,
        ]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for pattern in patterns {
                XCTAssertNil(text.range(of: pattern, options: .regularExpression), "\(file.lastPathComponent)：命中 \(pattern)")
            }
        }
    }

    private func render(_ width: Int, state: String, search: String = "", inspector: Bool? = nil,
                        prepare: (CanvasPageModel, GraphCanvasView) throws -> Void) throws {
        let model = CanvasPageModel()
        let host = NSHostingView(rootView: CanvasPage(model: model, initialSearch: search, initialInspector: inspector)
            .environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: width, height: 760),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        layout(host)
        let view = try XCTUnwrap(findCanvas(in: host))
        try prepare(model, view)
        layout(host)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, CGFloat(width))
        if ProcessInfo.processInfo.environment["PC06_SNAPSHOTS"] == "1" {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: Self.repo.appendingPathComponent("docs/evidence/PC06/\(width)-\(state).png"))
        }
    }

    private func layout(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        host.layoutSubtreeIfNeeded()
    }

    private func findCanvas(in view: NSView) -> GraphCanvasView? {
        if let canvas = view as? GraphCanvasView { return canvas }
        return view.subviews.lazy.compactMap { self.findCanvas(in: $0) }.first
    }

    private static var repo: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { path, _ in path.deletingLastPathComponent() }
    }
}
