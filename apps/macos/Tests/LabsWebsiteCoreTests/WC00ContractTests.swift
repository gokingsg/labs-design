import XCTest
@testable import LabsWebsiteCore

/// WC00 契约自检：风格资源、ID 生成、拖放载荷、分组标签、JSON 往返与导出门禁。
final class WC00ContractTests: XCTestCase {
    func testStylesLoadInWebOrder() throws {
        XCTAssertEqual(SiteStyles.all.count, 53)
        XCTAssertEqual(SiteStyles.all.prefix(3).map(\.id), ["editorial", "green", "amber"])
        XCTAssertEqual(Set(SiteStyles.all.map(\.id)).count, 53)
        XCTAssertEqual(SiteStyles.resolve(draft: nil, project: "dark")?.id, "editorial")
        XCTAssertEqual(SiteStyles.resolve(draft: "ant-design-web", project: "green")?.id, "ant-design-web")
        let ant = try XCTUnwrap(SiteStyles.style("ant-design-web"))
        XCTAssertEqual(ant.palette?["primary"], "#1677FF")
        XCTAssertEqual(ant.typography?.family, "Noto Sans SC")
        XCTAssertEqual(ant.platformTitle, "网页")
    }

    func testSequentialIDs() {
        var ids = WebsiteIDGenerator.sequential()
        XCTAssertEqual(ids.make("blk"), "blk_00000001")
        XCTAssertEqual(ids.make("el"), "el_00000002")
        var random = WebsiteIDGenerator.random
        XCTAssertNotNil(random.make("itm").range(of: "^itm_[0-9a-f]{8}$", options: .regularExpression))
    }

    func testDragPayload() {
        XCTAssertEqual(WebsiteDragPayload("asset:p1/ast_0123456789abcdef"), .asset("asset:p1/ast_0123456789abcdef"))
        XCTAssertEqual(WebsiteDragPayload("labs-website-preset:hero-split"), .preset("hero-split"))
        XCTAssertEqual(WebsiteDragPayload.preset("cta").string, "labs-website-preset:cta")
        XCTAssertNil(WebsiteDragPayload("labs-website-preset:"))
        XCTAssertNil(WebsiteDragPayload("https://example.com"))
        XCTAssertNil(WebsiteDragPayload("asset:only"))
    }

    func testAssetGroupTag() {
        XCTAssertEqual(WebsiteAssetGroupTag.tag("主视觉"), "网站分组:主视觉")
        XCTAssertEqual(WebsiteAssetGroupTag.group(of: "网站分组:人物"), "人物")
        XCTAssertNil(WebsiteAssetGroupTag.group(of: "人物"))
    }

    func testDraftRoundTrip() throws {
        let element = BlockElement(id: "el_00000002", kind: .items, display: .metrics,
                                   items: [ElementItem(id: "itm_00000003", title: "展出作品", meta: "48")])
        let block = WebsiteBlock(id: "blk_00000001", preset: "metrics", name: "关键数据",
                                 layout: BlockLayout(align: .center, columns: 4), elements: [element])
        let draft = WebsiteDraft(style: "green", blocks: [block], updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try WebsiteJSON.encoder().encode(draft)
        XCTAssertEqual(try WebsiteJSON.decoder().decode(WebsiteDraft.self, from: data), draft)
        XCTAssertTrue(draft.sameDesign(as: WebsiteDraft(style: "green", blocks: [block])))
        XCTAssertFalse(draft.sameDesign(as: WebsiteDraft(style: "amber", blocks: [block])))
        XCTAssertEqual(draft.assetGroups, ["主视觉", "图标与标识", "人物", "产品", "其它"])
    }

    func testExportGate() {
        func record(widths: [Int], passed: Bool, kinds: [WebsiteCheck.Kind] = WebsiteCheck.Kind.allCases) -> WebsiteVersionRecord {
            WebsiteVersionRecord(id: "v1-0000abcd", version: 1, runID: "0000abcd", createdAt: Date(), style: "editorial",
                                 blockCount: 1, widths: widths,
                                 checks: WebsiteWidths.all.flatMap { width in
                                     kinds.map { WebsiteCheck(kind: $0, width: width, passed: passed, detail: "") }
                                 },
                                 folder: "产出/网站/v1-0000abcd", snapshot: nil)
        }
        XCTAssertTrue(record(widths: [1440, 375], passed: true).exportable)
        XCTAssertEqual(record(widths: [1440, 375], passed: true).exportBlockers, [])
        XCTAssertFalse(record(widths: [1440], passed: true).exportable)
        XCTAssertEqual(record(widths: [1440], passed: true).exportBlockers, ["缺少 375 宽度的渲染"])
        XCTAssertFalse(record(widths: [1440, 375], passed: false).exportable)
        XCTAssertEqual(record(widths: [1440, 375], passed: false).exportBlockers, ["有 12 项检查未通过"])
        let extra = record(widths: [1440, 375, 1024], passed: true)
        XCTAssertFalse(extra.exportable)
        XCTAssertEqual(extra.exportBlockers, ["包含不支持的宽度：1024"])
        let partial = record(widths: [1440, 375], passed: true, kinds: [.overflow])
        XCTAssertFalse(partial.exportable, "每个宽度只有一项检查时不得导出")
        XCTAssertTrue(partial.exportBlockers.first?.hasPrefix("缺少检查：1440 · 内容完整") == true)
    }

    func testVariantsDefaultFirst() {
        XCTAssertEqual(ElementKind.heading.variants.first, "h2")
        XCTAssertEqual(ElementKind.button.variants, ["primary", "secondary", "link"])
        XCTAssertEqual(ElementKind.variantTitle("secondary"), "次要按钮")
        XCTAssertEqual(ElementKind.allCases.count, 8)
    }
}
