import AppKit
import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC10 端到端（第 1 批合入后由集成负责人补）：基础白模 → 加按钮、改对齐 → 填内容与图片 → 真实流水线双宽渲染检查 → 导出 ZIP。
/// 全部用真实实现：WebsiteEditor、WebsiteValidation、SiteBuilder、WKWebsiteRenderer、FileWebsiteStore、WebsiteExporter。
@MainActor
final class WebsiteEndToEndTests: XCTestCase {
    private func makeProject() throws -> (WebsiteProject, ProjectFolder) {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc10-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        if ProcessInfo.processInfo.environment["LABS_WC10_KEEP"] == nil {
            addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("设计开放日"), name: "设计开放日")
        return (WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: "editorial",
                               writable: true), folder)
    }

    private func png(_ color: NSColor, size: CGSize = CGSize(width: 480, height: 320)) throws -> Data {
        let image = NSImage(size: size)
        image.lockFocus(); color.setFill(); NSRect(origin: .zero, size: size).fill(); image.unlockFocus()
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    func testWireframeToExport() async throws {
        let (project, folder) = try makeProject()
        let picture = try folder.assets.add(AssetDraft(payload: .data(try png(.systemTeal)), mime: "image/png",
                                                       suggestedName: "主视觉", origin: .upload(filename: "主视觉.png"), mock: false))
        let store = FileWebsiteStore()
        let model = WebsiteCanvasModel(store: store, pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                       exporter: WebsiteExporter(store: store), ids: .sequential())
        model.saveDelay = .zero
        model.open(project)
        XCTAssertEqual(model.images.count, 1)

        // 白模：基础白模，首屏加一个按钮、改为居中。
        var ids = WebsiteIDGenerator.sequential(start: 1000)
        XCTAssertTrue(model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids))))
        XCTAssertEqual(model.draft.blocks.count, 7)
        let hero = try XCTUnwrap(model.draft.blocks.first { $0.preset == "hero-split" })
        var layout = hero.layout; layout.align = .center
        XCTAssertTrue(model.apply(.setLayout(hero.id, layout)))
        XCTAssertTrue(model.apply(.addElement(block: hero.id, kind: .button, at: nil)))

        // 内容：逐个元素填写。
        for block in model.draft.blocks {
            for element in block.elements { Self.fill(element, in: block.id, model: model, image: picture.record.id, projectID: project.id) }
        }
        XCTAssertEqual(model.blockingIssues, [], "\(model.blockingIssues.map(\.message))")

        // 设计：真实双宽渲染与检查。
        await model.generate()
        guard case .finished(let versionID) = model.renderState else { return XCTFail("生成失败：\(model.renderState)") }
        let version = try XCTUnwrap(model.versions.first { $0.id == versionID })
        XCTAssertEqual(Set(version.widths), [1440, 375])
        XCTAssertTrue(version.checks.allSatisfy(\.passed), "\(version.checks.filter { !$0.passed })")
        XCTAssertEqual(version.checks.count, 12)
        XCTAssertTrue(version.exportable)
        XCTAssertEqual(model.currentVersion?.id, versionID)

        // 交付：导出 ZIP。
        let zip = try XCTUnwrap(model.export(version), model.lastError ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
        XCTAssertEqual(model.exports.first?.status, .ok)
        let listing = Process()
        listing.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        listing.arguments = ["-Z1", zip.path]
        let pipe = Pipe(); listing.standardOutput = pipe
        try listing.run(); listing.waitUntilExit()
        let entries = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .split(separator: "\n").map(String.init)
        XCTAssertTrue(entries.contains("index.html") && entries.contains("css/site.css"), "\(entries)")
        XCTAssertTrue(entries.contains("assets/\(picture.record.id).png"), "\(entries)")

        if let evidence = ProcessInfo.processInfo.environment["LABS_WC10_EVIDENCE"], let root = model.folderURL(for: version) {
            for width in WebsiteWidths.all {
                let name = WebsiteVersionRecord.screenshotName(width: width)
                let target = URL(fileURLWithPath: evidence).appendingPathComponent("端到端-" + name)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: root.appendingPathComponent(name), to: target)
            }
        }
    }

    static func fill(_ element: BlockElement, in block: String, model: WebsiteCanvasModel, image: String, projectID: String) {
        var element = element
        let reference = "asset:\(projectID)/\(image)"
        switch element.kind {
        case .eyebrow: element.text = "2026 年 12 月 20 日 · 上海"
        case .heading: element.text = element.variant == "h1" ? "设计开放日 2026" : "这一年的设计"
        case .text: element.text = "一天时间，看见 Labs 团队这一年的设计、工具与方法。"
        case .button: element.text = element.variant == "secondary" ? "查看议程" : "立即报名"; element.href = "https://example.com/signup"
        case .image: element.asset = reference; element.alt = "活动主视觉"
        case .divider: break
        case .links:
            element.items = element.items.enumerated().map { index, item in
                var item = item
                let target = model.draft.blocks[[3, 2, 5, 4][index % 4]]
                item.title = ["议程", "数据", "报名", "问答"][index % 4]
                item.href = "#" + target.id
                return item
            }
        case .items:
            element.items = element.items.enumerated().map { index, item in
                var item = item
                item.title = "条目 \(index + 1)"
                item.text = "说明文字 \(index + 1)"
                item.meta = element.display == .metrics ? "\(12 * (index + 1))" : "1\(index):00"
                if element.display == .logos || element.display == .gallery { item.asset = reference; item.alt = "图片 \(index + 1)" }
                return item
            }
        }
        XCTAssertTrue(model.apply(.updateElement(block: block, element)), model.lastError ?? "")
    }
}
