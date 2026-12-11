import XCTest
@testable import LabsWebsiteCore

final class WC01RandomEditTests: XCTestCase {
    private struct Random {
        var state: UInt64 = 0x21e7_05a1_c044_3119
        mutating func below(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(bound))
        }
        mutating func pick<T>(_ values: [T]) -> T? {
            values.isEmpty ? nil : values[below(values.count)]
        }
    }

    func testFiveHundredMixedEditsPreserveInvariants() throws {
        var random = Random(), ids = WebsiteIDGenerator.sequential()
        let stamp = Date(timeIntervalSince1970: 42)
        var draft = WebsiteDraft(blocks: BlockPresets.basicWireframe(ids: &ids), updatedAt: stamp)
        var accepted = 0, rejected = 0
        for step in 0..<500 {
            let command = makeCommand(draft, step: step, random: &random, ids: &ids)
            let before = draft
            do {
                let selection = try WebsiteEditor.apply(command, to: &draft, ids: &ids)
                assertSelection(selection, in: draft)
                accepted += 1
            } catch {
                XCTAssertTrue(error is WebsiteEditError, "第 \(step) 步：\(command)")
                XCTAssertEqual(draft, before, "第 \(step) 步：\(command)")
                rejected += 1
            }
            XCTAssertEqual(draft.updatedAt, stamp)
            try checkInvariants(draft)
            XCTAssertTrue(draft.assetReferences.allSatisfy { $0 == "asset:project/ast_0123456789abcdef" })
        }
        XCTAssertGreaterThan(accepted, 200)
        XCTAssertGreaterThan(rejected, 100)
    }

    private func assertSelection(_ selection: WebsiteSelection, in draft: WebsiteDraft) {
        if let block = selection.block { XCTAssertNotNil(draft.block(id: block)) }
        if let element = selection.element, let block = selection.block {
            XCTAssertNotNil(draft.element(id: element, in: block))
        } else { XCTAssertNil(selection.element) }
        if let item = selection.item, let element = selection.element, let block = selection.block {
            XCTAssertNotNil(draft.item(id: item, in: element, block: block))
        } else { XCTAssertNil(selection.item) }
    }

    private func makeCommand(_ draft: WebsiteDraft, step: Int, random: inout Random, ids: inout WebsiteIDGenerator) -> WebsiteEdit {
        let bad = random.below(4) == 0
        let preset = random.pick(BlockPresets.all)?.id ?? "nav"
        let block = random.pick(draft.blocks)
        let element = random.pick(block?.elements ?? [])
        let groups = draft.blocks.flatMap { b in b.elements.filter { $0.kind == .items || $0.kind == .links }.map { (b.id, $0) } }
        let group = random.pick(groups)
        let item = random.pick(group?.1.items ?? [])
        let b = block?.id ?? "missing", e = element?.id ?? "missing"
        let g = group?.0 ?? "missing", ge = group?.1.id ?? "missing", i = item?.id ?? "missing"
        switch random.below(18) {
        case 0, 17:
            return .insertBlock(preset: preset, at: bad ? -1 : random.below(draft.blocks.count + 1))
        case 1: return .duplicateBlock(bad ? "missing" : b)
        case 2: return .removeBlock(bad ? "missing" : b)
        case 3: return .moveBlock(b, to: bad ? draft.blocks.count : random.below(max(1, draft.blocks.count)))
        case 4: return .renameBlock(b, name: bad ? "" : "区块 \(step)")
        case 5: return .setLayout(b, .init(columns: bad ? 7 : random.below(6) + 1))
        case 6:
            let kind = random.pick(ElementKind.allCases) ?? .text
            return .addElement(block: b, kind: kind, at: bad ? -1 : nil)
        case 7: return .removeElement(block: b, element: bad ? "missing" : e)
        case 8:
            return .moveElement(block: b, element: e, to: bad ? -1 : random.below(max(1, block?.elements.count ?? 0)))
        case 9:
            var update = element ?? BlockElement(id: e, kind: .text)
            if bad { update.variant = "bad" }
            else if update.kind == .image { update.asset = "asset:project/ast_0123456789abcdef" }
            else if let variant = random.pick(update.kind.variants) { update.variant = variant }
            return .updateElement(block: b, update)
        case 10: return .addItem(block: g, element: ge, at: bad ? -1 : nil)
        case 11: return .removeItem(block: g, element: ge, item: bad ? "missing" : i)
        case 12:
            return .moveItem(block: g, element: ge, item: i, to: bad ? -1 : random.below(max(1, group?.1.items.count ?? 0)))
        case 13:
            var update = item ?? ElementItem(id: i)
            update.title = "条目 \(step)"
            update.href = bad ? "data:text/plain,a" : "#开始"
            return .updateItem(block: g, element: ge, update)
        case 14: return .setStyle(bad ? "unknown" : random.pick(["green", "amber", "editorial"]))
        case 15: return .setAssetGroups(bad ? (0...WebsiteLimits.assetGroups).map { "组\($0)" } : [" 产品 ", "主视觉", "产品"])
        default:
            if bad, let block { return .replaceBlocks([block, block]) }
            return .replaceBlocks(BlockPresets.basicWireframe(ids: &ids))
        }
    }
}
