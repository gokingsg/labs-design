import XCTest
@testable import LabsWebsiteCore

final class WC01EditorTests: XCTestCase {
    private struct Fixture {
        var ids = WebsiteIDGenerator.sequential()
        var draft: WebsiteDraft
        let block: WebsiteBlock
        let other: WebsiteBlock
        let links: BlockElement
        let button: BlockElement
        let item: ElementItem

        init() throws {
            block = try XCTUnwrap(BlockPresets.makeBlock("nav", ids: &ids))
            other = try XCTUnwrap(BlockPresets.makeBlock("cards", ids: &ids))
            links = try XCTUnwrap(block.elements.first { $0.kind == .links })
            button = try XCTUnwrap(block.elements.first { $0.kind == .button })
            item = try XCTUnwrap(links.items.first)
            draft = WebsiteDraft(blocks: [block, other], updatedAt: Date(timeIntervalSince1970: 123))
        }

        mutating func apply(_ command: WebsiteEdit) throws -> WebsiteSelection {
            try WebsiteEditor.apply(command, to: &draft, ids: &ids)
        }

        mutating func reject(_ command: WebsiteEdit, _ code: WebsiteEditError.Code,
                             file: StaticString = #filePath, line: UInt = #line) {
            let before = draft
            XCTAssertThrowsError(try apply(command), "\(command)", file: file, line: line) { error in
                XCTAssertEqual((error as? WebsiteEditError)?.code, code, file: file, line: line)
                XCTAssertNotNil(error.localizedDescription.range(of: #"[\u4e00-\u9fff]"#, options: .regularExpression), file: file, line: line)
            }
            XCTAssertEqual(draft, before, file: file, line: line)
        }
    }

    func testBlockCommandsAndSelections() throws {
        var f = try Fixture()
        let stamp = f.draft.updatedAt
        let newID = try XCTUnwrap(f.apply(.insertBlock(preset: "hero-split", at: 1)).block)
        XCTAssertEqual(f.draft.blocks.map(\.id), [f.block.id, newID, f.other.id])
        let copiedID = try XCTUnwrap(f.apply(.duplicateBlock(f.block.id)).block)
        var copy = f.draft.blocks[1]
        XCTAssertEqual(copy.id, copiedID)
        XCTAssertNotEqual(copy.id, f.block.id)
        // 去掉 ID 后内容完全相同，且每个子节点都换了 ID。
        copy.id = f.block.id
        for e in copy.elements.indices {
            XCTAssertNotEqual(copy.elements[e].id, f.block.elements[e].id)
            copy.elements[e].id = f.block.elements[e].id
            for i in copy.elements[e].items.indices {
                XCTAssertNotEqual(copy.elements[e].items[i].id, f.block.elements[e].items[i].id)
                copy.elements[e].items[i].id = f.block.elements[e].items[i].id
            }
        }
        XCTAssertEqual(copy, f.block)
        XCTAssertEqual(try f.apply(.moveBlock(f.block.id, to: 3)), WebsiteSelection(block: f.block.id))
        XCTAssertEqual(f.draft.blocks.map(\.id), [copiedID, newID, f.other.id, f.block.id])
        XCTAssertEqual(try f.apply(.removeBlock(newID)), WebsiteSelection(block: f.other.id))
        XCTAssertEqual(try f.apply(.removeBlock(f.block.id)), WebsiteSelection(block: f.other.id))
        XCTAssertEqual(try f.apply(.renameBlock(copiedID, name: "快捷入口")), WebsiteSelection(block: copiedID))
        XCTAssertEqual(f.draft.blocks.first?.name, "快捷入口")
        let layout = BlockLayout(arrangement: .split, align: .trailing, mediaSide: .start, columns: 6, width: .full)
        XCTAssertEqual(try f.apply(.setLayout(copiedID, layout)), WebsiteSelection(block: copiedID))
        XCTAssertEqual(f.draft.blocks.first?.layout, layout)
        XCTAssertEqual(f.draft.updatedAt, stamp)
        try checkInvariants(f.draft)
    }

    func testRejectBadBlockCommands() throws {
        var f = try Fixture()
        f.reject(.insertBlock(preset: "missing", at: 0), .unknownPreset)
        f.reject(.insertBlock(preset: "nav", at: -1), .invalidIndex)
        f.reject(.insertBlock(preset: "nav", at: 3), .invalidIndex)
        f.reject(.duplicateBlock("missing"), .notFound)
        f.reject(.removeBlock("missing"), .notFound)
        f.reject(.moveBlock(f.block.id, to: 2), .invalidIndex)
        f.reject(.moveBlock(f.block.id, to: -1), .invalidIndex)
        f.reject(.renameBlock(f.block.id, name: " \n"), .invalidValue)
        f.reject(.renameBlock(f.block.id, name: String(repeating: "区", count: 61)), .invalidValue)
        f.reject(.setLayout(f.block.id, .init(columns: 0)), .invalidValue)
        f.reject(.setLayout(f.block.id, .init(columns: 7)), .invalidValue)
        while f.draft.blocks.count < WebsiteLimits.blocks {
            _ = try f.apply(.insertBlock(preset: "text", at: f.draft.blocks.count))
        }
        f.reject(.duplicateBlock(f.block.id), .blockLimit)
        f.reject(.insertBlock(preset: "text", at: 0), .blockLimit)
    }

    func testElementCommandsAndSelections() throws {
        var f = try Fixture()
        let id = try XCTUnwrap(f.apply(.addElement(block: f.block.id, kind: .image, at: 1)).element)
        XCTAssertEqual(f.draft.blocks[0].elements[1].id, id)
        let end = try XCTUnwrap(f.apply(.addElement(block: f.block.id, kind: .divider, at: nil)).element)
        XCTAssertEqual(f.draft.blocks[0].elements.last?.id, end)
        XCTAssertEqual(try f.apply(.moveElement(block: f.block.id, element: end, to: 0)), WebsiteSelection(block: f.block.id, element: end))
        XCTAssertEqual(f.draft.blocks[0].elements.first?.id, end)
        XCTAssertEqual(try f.apply(.removeElement(block: f.block.id, element: id)), WebsiteSelection(block: f.block.id, element: f.links.id))
        var button = f.button
        button.href = "#开始"
        button.text = String(repeating: "字", count: WebsiteLimits.labelLength)
        button.variant = "secondary"
        XCTAssertEqual(try f.apply(.updateElement(block: f.block.id, button)), WebsiteSelection(block: f.block.id, element: button.id))
        XCTAssertEqual(f.draft.element(id: button.id, in: f.block.id), button)
        for element in f.draft.blocks[0].elements.dropLast() { _ = try f.apply(.removeElement(block: f.block.id, element: element.id)) }
        XCTAssertEqual(try f.apply(.removeElement(block: f.block.id, element: button.id)), WebsiteSelection(block: f.block.id))
    }

    func testRejectBadElementCommands() throws {
        var f = try Fixture()
        f.reject(.addElement(block: f.block.id, kind: .image, at: -1), .invalidIndex)
        f.reject(.addElement(block: f.block.id, kind: .image, at: 4), .invalidIndex)
        f.reject(.removeElement(block: f.other.id, element: f.button.id), .notFound)
        f.reject(.moveElement(block: f.block.id, element: f.button.id, to: f.block.elements.count), .invalidIndex)
        f.reject(.updateElement(block: f.other.id, f.button), .notFound)
        var changed = f.button
        changed.kind = .heading
        f.reject(.updateElement(block: f.block.id, changed), .kindChanged)
        changed = f.button
        changed.variant = "h1"
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        changed = f.button
        changed.text = String(repeating: "字", count: WebsiteLimits.labelLength + 1)
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        changed = f.button
        changed.href = "relative"
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        changed = f.button
        changed.display = .metrics
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        changed = f.links
        changed.items.append(f.item)
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        changed = f.links
        changed.items[0].title = String(repeating: "字", count: WebsiteLimits.labelLength + 1)
        f.reject(.updateElement(block: f.block.id, changed), .invalidValue)
        while f.draft.blocks[0].elements.count < WebsiteLimits.elementsPerBlock {
            _ = try f.apply(.addElement(block: f.block.id, kind: .divider, at: nil))
        }
        f.reject(.addElement(block: f.block.id, kind: .image, at: nil), .elementLimit)
    }

    func testItemCommandsAndSelections() throws {
        var f = try Fixture()
        let b = f.block.id, e = f.links.id
        let id = try XCTUnwrap(f.apply(.addItem(block: b, element: e, at: 1)).item)
        XCTAssertEqual(f.draft.blocks[0].elements[1].items[1].id, id)
        let end = try XCTUnwrap(f.apply(.addItem(block: b, element: e, at: nil)).item)
        XCTAssertEqual(f.draft.blocks[0].elements[1].items.last?.id, end)
        XCTAssertEqual(try f.apply(.moveItem(block: b, element: e, item: id, to: 0)), WebsiteSelection(block: b, element: e, item: id))
        XCTAssertEqual(f.draft.blocks[0].elements[1].items.first?.id, id)
        var item = f.item
        item.title = "活动议程"
        item.href = "#议程"
        XCTAssertEqual(try f.apply(.updateItem(block: b, element: e, item)), WebsiteSelection(block: b, element: e, item: item.id))
        XCTAssertEqual(f.draft.item(id: item.id, in: e, block: b), item)
        XCTAssertEqual(try f.apply(.removeItem(block: b, element: e, item: id)), WebsiteSelection(block: b, element: e, item: item.id))
        for item in f.draft.blocks[0].elements[1].items.dropLast() { _ = try f.apply(.removeItem(block: b, element: e, item: item.id)) }
        XCTAssertEqual(try f.apply(.removeItem(block: b, element: e, item: end)), WebsiteSelection(block: b, element: e))
    }

    func testRejectBadItemCommands() throws {
        var f = try Fixture()
        let b = f.block.id, e = f.links.id
        f.reject(.addItem(block: b, element: e, at: 5), .invalidIndex)
        f.reject(.addItem(block: b, element: f.button.id, at: nil), .invalidValue)
        f.reject(.removeItem(block: b, element: e, item: "missing"), .notFound)
        f.reject(.moveItem(block: b, element: e, item: f.item.id, to: -1), .invalidIndex)
        f.reject(.moveItem(block: b, element: e, item: f.item.id, to: 4), .invalidIndex)
        f.reject(.updateItem(block: b, element: f.button.id, f.item), .invalidValue)
        var item = f.item
        item.title = String(repeating: "字", count: WebsiteLimits.labelLength + 1)
        f.reject(.updateItem(block: b, element: e, item), .invalidValue)
        item = f.item
        item.href = "javascript:noop"
        f.reject(.updateItem(block: b, element: e, item), .invalidValue)
        let group = try XCTUnwrap(f.other.elements.first { $0.kind == .items })
        item = try XCTUnwrap(group.items.first)
        item.meta = String(repeating: "字", count: WebsiteLimits.itemFieldLength + 1)
        f.reject(.updateItem(block: f.other.id, element: group.id, item), .invalidValue)
        for (block, element, limit) in [(b, f.links, WebsiteLimits.linksPerElement), (f.other.id, group, WebsiteLimits.itemsPerElement)] {
            for _ in element.items.count..<limit { _ = try f.apply(.addItem(block: block, element: element.id, at: nil)) }
            f.reject(.addItem(block: block, element: element.id, at: nil), .itemLimit)
        }
    }

    func testPageCommandsAndRollback() throws {
        var f = try Fixture()
        let stamp = f.draft.updatedAt
        XCTAssertEqual(try f.apply(.setStyle("green")), WebsiteSelection())
        XCTAssertEqual(f.draft.style, "green")
        f.reject(.setStyle("unknown"), .invalidValue)
        _ = try f.apply(.setStyle(nil))
        XCTAssertNil(f.draft.style)
        XCTAssertEqual(try f.apply(.setAssetGroups([" 主视觉 ", "\n", "人物", "主视觉", "人物\t"])), WebsiteSelection())
        XCTAssertEqual(f.draft.assetGroups, ["主视觉", "人物"])
        let name = String(repeating: "组", count: WebsiteLimits.assetGroupNameLength)
        _ = try f.apply(.setAssetGroups(Array(repeating: name, count: WebsiteLimits.assetGroups + 1)))
        XCTAssertEqual(f.draft.assetGroups, [name])
        f.reject(.setAssetGroups([name + "字"]), .invalidValue)
        f.reject(.setAssetGroups((0...WebsiteLimits.assetGroups).map { "组\($0)" }), .invalidValue)
        f.reject(.replaceBlocks(Array(repeating: f.block, count: WebsiteLimits.blocks + 1)), .blockLimit)
        f.reject(.replaceBlocks([f.block, f.block]), .invalidValue)
        var malformed = f.other
        malformed.layout.columns = 7
        f.reject(.replaceBlocks([f.block, malformed]), .invalidValue)
        malformed = f.other
        malformed.elements[0].id = f.block.elements[0].id
        f.reject(.replaceBlocks([f.block, malformed]), .invalidValue)
        malformed.elements[0].id = "el_ABCDEF00"
        f.reject(.replaceBlocks([malformed]), .invalidValue)
        let wireframe = BlockPresets.basicWireframe(ids: &f.ids)
        XCTAssertEqual(try f.apply(.replaceBlocks(wireframe)), WebsiteSelection(block: wireframe.first?.id))
        XCTAssertEqual(f.draft.blocks, wireframe)
        XCTAssertEqual(f.draft.assetGroups, [name])
        XCTAssertEqual(f.draft.updatedAt, stamp)
        XCTAssertEqual(try f.apply(.replaceBlocks([])), WebsiteSelection())
        XCTAssertTrue(f.draft.blocks.isEmpty)
    }

    func testIDCollisionsAndQueries() throws {
        var f = try Fixture()
        f.ids = .sequential()
        f.reject(.insertBlock(preset: "nav", at: 0), .invalidValue)
        f.ids = WebsiteIDGenerator { _ in "bad" }
        f.reject(.duplicateBlock(f.block.id), .invalidValue)
        XCTAssertNil(f.draft.block(id: "missing"))
        XCTAssertNil(f.draft.element(id: f.button.id, in: f.other.id))
        XCTAssertNil(f.draft.item(id: f.item.id, in: f.links.id, block: f.other.id))
        let asset = "asset:project/ast_0123456789abcdef", second = "asset:project/ast_1234567890abcdef"
        let groupIndex = try XCTUnwrap(f.draft.blocks[1].elements.firstIndex { $0.kind == .items })
        f.draft.blocks[1].elements[groupIndex].items[0].asset = asset
        f.draft.blocks[1].elements[groupIndex].items[1].asset = second
        f.draft.blocks[0].elements.append(BlockElement(id: "el_eeeeeeee", kind: .image, asset: asset))
        XCTAssertEqual(f.draft.assetReferences, [asset, second])
    }
}
