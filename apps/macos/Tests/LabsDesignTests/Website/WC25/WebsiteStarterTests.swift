import Foundation
import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

/// 两个测试站点，沿用 WC02 测试图。仅写临时项目与显式指定的验收目录。
@MainActor final class WC25StarterTests: XCTestCase {
    func testBothStartersFromStructureThroughVerifiedZIP() async throws {
        let root = (0..<7).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        for starter in WebsiteStarter.allCases {
            let f = try WC07Fixture()
            defer { f.dispose() }
            let event = starter == .event
            let name = event ? "纸上工作坊" : "纸样研究室"
            var project = f.project
            project.name = name + " · 测试示例"
            let model = WebsitePageHost.makeModel()
            var ids = WebsiteIDGenerator.sequential()
            let blocks = starter.blocks(ids: &ids)
            model.open(project)
            XCTAssertTrue(model.apply(.replaceBlocks(blocks)))
            XCTAssertFalse(model.blockingIssues.isEmpty)
            let images = try (1...3).map { i -> String in
                let url = root.appendingPathComponent("docs/evidence/WC02/sample/assets/ast_000000000000000\(i).png")
                let image = try f.folder.assets.add(AssetDraft(payload: .data(Data(contentsOf: url)), mime: "image/png",
                    suggestedName: "测试图 \(i)", origin: .upload(filename: url.lastPathComponent), mock: true))
                return "asset:\(project.id)/\(image.record.id)"
            }
            model.refreshImages()
            model.stage = .content
            for (b, block) in blocks.enumerated() {
                for var element in block.elements {
                    switch element.kind {
                    case .heading:
                        if b == 0 { element.text = name }
                        if b == 1 { element.text = event ? "把春天印在纸上" : "折痕之间" }
                    case .eyebrow: element.text = event ? "测试示例 · 周六 14:00 · 手工印刷" : "测试示例 · 纸张与印刷实验"
                    case .image:
                        element.asset = images[b == 1 ? (event ? 1 : 0) : 2]
                        element.alt = "纸张叠印构图"
                    case .text:
                        if b == 1 { element.text = event ? "从一片叶子的纹理开始，亲手印一组独一无二的明信片。" : "通过纸的折叠、套色与透光，研究一张平面如何成为空间。" }
                        if b == 3 { element.text = "先在薄纸上压出折痕，再沿折痕反复套印。油墨在纸面停留的深浅，记录了每一次施压的力度。" }
                        if b == 4 { element.text = "离线测试示例，以下邮件地址仅用于演示。" }
                        if b == 5 { element.text = name + " · 测试示例" }
                    case .button:
                        if b == 4 { element.href = "mailto:studio@example.invalid" }
                    case .items:
                        for i in element.items.indices {
                            if b == 3 {
                                element.items[i].title = ["需要印刷经验吗？","要带什么？","能带走作品吗？","如何报名？"][i]
                                element.items[i].text = ["从试印开始，初学者也能跟上。","带一片平整的叶子，纸张和油墨由现场提供。","可以，完成后请等待油墨晾干。","这是测试示例，不接受实际报名。"][i]
                            } else if event {
                                element.items[i].meta = ["14:00","14:20","15:00","15:40"][i]
                                element.items[i].title = ["挑选叶片","调色试印","套印成组","装袋带走"][i]
                            } else {
                                element.items[i].asset = images[i]
                                element.items[i].title = ["一页森林","午间日照","蓝色回声"][i]
                                element.items[i].alt = element.items[i].title
                                element.items[i].text = ["半透明纸叠印","双色试样","几何折页"][i]
                            }
                        }
                    default: break
                    }
                    XCTAssertTrue(model.apply(.updateElement(block: block.id, element)))
                }
            }
            var design = model.draft
            var look = WebsiteAppearance()
            look.titleSize = event ? 60 : 76
            look.serif = !event
            look.accent = event ? "#91421F" : "#264E39"
            look.spacing = 18
            design.appearance = look
            XCTAssertTrue(model.applyDesign(design))
            XCTAssertTrue(model.blockingIssues.isEmpty, "\(model.blockingIssues)")
            await model.generate()
            let version = try XCTUnwrap(model.currentVersion, "\(model.renderState)")
            XCTAssertTrue(version.exportable, "\(version.exportBlockers)")
            let url = try await model.exportCurrentVersion()
            if let path = ProcessInfo.processInfo.environment["LABS_WC25_EVIDENCE"] {
                let dest = URL(fileURLWithPath: path).appendingPathComponent(name + "-测试示例.zip")
                try Data(contentsOf: url).write(to: dest, options: .atomic)
            }
            let folder = try XCTUnwrap(model.folderURL(for: version))
            try Data("已改动".utf8).write(to: folder.appendingPathComponent("index.html"))
            do {
                _ = try await model.exportCurrentVersion()
                XCTFail("不能导出被替换的网页")
            } catch { XCTAssertTrue(error.localizedDescription.contains("不一致")) }
            model.close()
        }
    }
}
