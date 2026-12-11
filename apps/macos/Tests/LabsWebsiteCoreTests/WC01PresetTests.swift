import XCTest
@testable import LabsWebsiteCore

final class WC01PresetTests: XCTestCase {
    func testCatalogOrderAndMetadata() {
        let groups: [(String, [String])] = [
            ("导航与页脚", ["nav", "footer"]), ("首屏", ["hero-center", "hero-split"]),
            ("内容", ["split", "text", "cards", "list", "gallery"]), ("数据与流程", ["metrics", "steps"]),
            ("信任", ["logos", "quote"]), ("转化", ["faq", "cta"]),
        ]
        XCTAssertEqual(BlockPresets.categories, groups.map { $0.0 })
        XCTAssertEqual(BlockPresets.all.map(\.id), groups.flatMap { $0.1 })
        for (category, ids) in groups {
            XCTAssertEqual(BlockPresets.all.filter { $0.category == category }.map(\.id), ids)
        }
        for preset in BlockPresets.all {
            XCTAssertEqual(BlockPresets.preset(preset.id), preset)
            XCTAssertFalse(preset.name.isEmpty)
            XCTAssertTrue(preset.summary.hasSuffix("。"))
            XCTAssertFalse(preset.symbol.isEmpty)
        }
        XCTAssertNil(BlockPresets.preset("missing"))
        var ids = WebsiteIDGenerator.sequential()
        XCTAssertNil(BlockPresets.makeBlock("missing", ids: &ids))
        XCTAssertEqual(ids.make("blk"), "blk_00000001")
    }

    func testEveryPresetStructureAndReproducibility() throws {
        let kinds: [[ElementKind]] = [
            [.heading, .links, .button], [.links, .text], [.eyebrow, .heading, .text, .button, .button],
            [.eyebrow, .heading, .text, .button, .button, .image], [.heading, .text, .image], [.heading, .text],
            [.heading, .items], [.heading, .items], [.heading, .items], [.heading, .items], [.heading, .items],
            [.heading, .items], [.text, .eyebrow], [.heading, .items], [.heading, .text, .button],
        ]
        let expectedGroups: [String: (ItemsDisplay, Int, Int)] = [
            "cards": (.cards, 3, 3), "list": (.list, 3, 1), "gallery": (.gallery, 6, 3),
            "metrics": (.metrics, 4, 4), "steps": (.steps, 4, 4), "logos": (.logos, 6, 6), "faq": (.faq, 4, 1),
        ]
        var ids = WebsiteIDGenerator.sequential(), again = WebsiteIDGenerator.sequential()
        var draft = WebsiteDraft()
        for (index, preset) in BlockPresets.all.enumerated() {
            let block = try XCTUnwrap(BlockPresets.makeBlock(preset.id, ids: &ids))
            XCTAssertEqual(block, BlockPresets.makeBlock(preset.id, ids: &again))
            XCTAssertEqual(block.name, preset.name)
            XCTAssertEqual(block.preset, preset.id)
            XCTAssertEqual(block.elements.map(\.kind), kinds[index], preset.id)
            for element in block.elements {
                XCTAssertEqual(element, BlockElement(id: element.id, kind: element.kind, variant: element.variant,
                                                     display: element.display, items: element.items))
                XCTAssertEqual(element.items, element.items.map { ElementItem(id: $0.id) })
                if element.kind == .items {
                    let (display, count, columns) = try XCTUnwrap(expectedGroups[preset.id])
                    XCTAssertEqual(element.display, display)
                    XCTAssertEqual(element.items.count, count)
                    XCTAssertEqual(block.layout.columns, columns)
                } else {
                    XCTAssertNil(element.display)
                    XCTAssertEqual(element.items.count, element.kind == .links ? 4 : 0)
                }
            }
            draft.blocks.append(block)
        }
        let blocks = Dictionary(uniqueKeysWithValues: draft.blocks.map { ($0.preset, $0) })
        XCTAssertEqual(blocks["nav"]?.layout.arrangement, .bar)
        XCTAssertEqual(blocks["footer"]?.layout.arrangement, .bar)
        XCTAssertEqual(blocks["footer"]?.elements.last?.variant, "small")
        XCTAssertEqual(blocks["hero-center"]?.layout.align, .center)
        XCTAssertEqual(blocks["hero-center"]?.layout.arrangement, .stack)
        XCTAssertEqual(blocks["hero-split"]?.layout.arrangement, .split)
        XCTAssertEqual(blocks["hero-split"]?.layout.mediaSide, .end)
        XCTAssertEqual(blocks["hero-split"]?.elements.map(\.variant), ["", "h1", "lead", "primary", "secondary", ""])
        XCTAssertEqual(blocks["split"]?.layout.arrangement, .split)
        XCTAssertEqual(blocks["text"]?.layout.width, .narrow)
        XCTAssertEqual(blocks["faq"]?.layout.width, .narrow)
        XCTAssertEqual(blocks["logos"]?.layout.align, .center)
        XCTAssertEqual(blocks["quote"]?.layout.align, .center)
        XCTAssertEqual(blocks["quote"]?.elements.first?.variant, "quote")
        XCTAssertEqual(blocks["cta"]?.layout.align, .center)
        XCTAssertEqual(blocks["cta"]?.layout.surface, .inverse)
        try checkInvariants(draft)
    }

    func testDefaultElementsAndBasicWireframe() throws {
        var ids = WebsiteIDGenerator.sequential(), again = WebsiteIDGenerator.sequential()
        for kind in ElementKind.allCases {
            let element = BlockPresets.makeElement(kind, ids: &ids)
            XCTAssertEqual(element, BlockPresets.makeElement(kind, ids: &again))
            XCTAssertEqual(element.variant, kind.variants.first ?? "")
            XCTAssertEqual(element.display, kind == .items ? .cards : nil)
            XCTAssertEqual(element.items.count, [.items, .links].contains(kind) ? 3 : 0)
        }
        let blocks = BlockPresets.basicWireframe(ids: &ids)
        XCTAssertEqual(blocks.map(\.preset), ["nav", "hero-split", "metrics", "steps", "faq", "cta", "footer"])
        XCTAssertEqual(blocks, BlockPresets.basicWireframe(ids: &again))
        try checkInvariants(WebsiteDraft(blocks: blocks))
    }
}

func checkInvariants(_ draft: WebsiteDraft, file: StaticString = #filePath, line: UInt = #line) throws {
    let idPattern = try NSRegularExpression(pattern: #"\A[0-9a-f]{8}\z"#)
    var used: Set<String> = []
    func checkID(_ id: String, _ prefix: String) {
        let suffix = String(id.dropFirst(prefix.count))
        XCTAssertTrue(id.hasPrefix(prefix), id, file: file, line: line)
        XCTAssertNotNil(idPattern.firstMatch(in: suffix, range: NSRange(suffix.startIndex..., in: suffix)), id, file: file, line: line)
        XCTAssertTrue(used.insert(id).inserted, id, file: file, line: line)
    }
    XCTAssertLessThanOrEqual(draft.blocks.count, WebsiteLimits.blocks, file: file, line: line)
    XCTAssertLessThanOrEqual(draft.assetGroups.count, WebsiteLimits.assetGroups, file: file, line: line)
    XCTAssertEqual(draft.assetGroups.count, Set(draft.assetGroups).count, file: file, line: line)
    XCTAssertTrue(draft.assetGroups.allSatisfy { !$0.isEmpty && $0.count <= WebsiteLimits.assetGroupNameLength }, file: file, line: line)
    for block in draft.blocks {
        checkID(block.id, "blk_")
        XCTAssertLessThanOrEqual(block.name.count, WebsiteLimits.blockNameLength, file: file, line: line)
        XCTAssertTrue(WebsiteLimits.columns.contains(block.layout.columns), file: file, line: line)
        XCTAssertLessThanOrEqual(block.elements.count, WebsiteLimits.elementsPerBlock, file: file, line: line)
        for element in block.elements {
            checkID(element.id, "el_")
            let variants = element.kind.variants
            XCTAssertTrue(variants.isEmpty ? element.variant.isEmpty : variants.contains(element.variant), file: file, line: line)
            XCTAssertTrue(element.kind == .items || element.display == nil, file: file, line: line)
            let limit = element.kind == .links ? WebsiteLimits.linksPerElement : element.kind == .items ? WebsiteLimits.itemsPerElement : 0
            XCTAssertLessThanOrEqual(element.items.count, limit, file: file, line: line)
            let textLimit = element.kind == .button ? WebsiteLimits.labelLength
                : [.heading, .eyebrow].contains(element.kind) ? WebsiteLimits.headingLength : WebsiteLimits.textLength
            XCTAssertLessThanOrEqual(element.text.count, textLimit, file: file, line: line)
            XCTAssertLessThanOrEqual(element.alt.count, WebsiteLimits.altLength, file: file, line: line)
            XCTAssertTrue(element.href.isEmpty || WebsiteValidation.isValidHref(element.href), file: file, line: line)
            for item in element.items {
                checkID(item.id, "itm_")
                let titleLimit = element.kind == .links ? WebsiteLimits.labelLength : WebsiteLimits.itemFieldLength
                XCTAssertLessThanOrEqual(item.title.count, titleLimit, file: file, line: line)
                for value in [item.text, item.meta, item.alt] {
                    XCTAssertLessThanOrEqual(value.count, WebsiteLimits.itemFieldLength, file: file, line: line)
                }
                XCTAssertTrue(item.href.isEmpty || WebsiteValidation.isValidHref(item.href), file: file, line: line)
            }
        }
    }
}
