import AppKit
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
final class WC05CanvasTests: XCTestCase {
    func testStructureEditsAndUndoRedo() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let hero = try fixture.insert("hero-split")
        XCTAssertEqual(hero.id, "blk_00000001")
        XCTAssertTrue(model.apply(.renameBlock(hero.id, name: "活动首屏")))
        var layout = hero.layout
        layout.align = .center; layout.arrangement = .stack
        XCTAssertTrue(model.apply(.setLayout(hero.id, layout)))
        XCTAssertEqual(model.selectedBlock?.layout, layout)

        XCTAssertTrue(model.apply(.addElement(block: hero.id, kind: .button, at: 2)))
        let added = try XCTUnwrap(model.selectedElement)
        XCTAssertEqual(added.variant, "primary")
        XCTAssertEqual(model.selectedBlock?.elements[2].id, added.id)
        XCTAssertTrue(WebsiteCanvasDrop.moveElement(added.id, block: hero.id, toGap: hero.elements.count + 1, model: model))
        XCTAssertEqual(model.selectedBlock?.elements.last?.id, added.id)
        XCTAssertTrue(WebsiteCanvasDrop.moveElement(added.id, block: hero.id, toGap: 0, model: model))
        XCTAssertEqual(model.selectedBlock?.elements.first?.id, added.id)
        XCTAssertTrue(model.apply(.removeElement(block: hero.id, element: added.id)))
        XCTAssertEqual(model.selectedBlock?.elements, hero.elements)
        model.undo()
        XCTAssertEqual(model.selectedBlock?.elements.first, added)
        model.redo()
        XCTAssertEqual(model.selectedBlock?.elements, hero.elements)

        XCTAssertTrue(model.apply(.duplicateBlock(hero.id)))
        let copy = try XCTUnwrap(model.selectedBlock)
        XCTAssertNotEqual(copy.id, hero.id)
        XCTAssertEqual(copy.name, "活动首屏")
        XCTAssertEqual(copy.layout, layout)
        XCTAssertTrue(Set(copy.elements.map(\.id)).isDisjoint(with: hero.elements.map(\.id)))
        XCTAssertTrue(model.apply(.removeBlock(copy.id)))
        XCTAssertEqual(model.draft.blocks.map(\.id), [hero.id])
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.id), [hero.id, copy.id])
        model.redo()
        model.flushSave()
        XCTAssertFalse(model.hasUnsavedChanges)
        let stored = try XCTUnwrap(model.store.loadDraft(fixture.project))
        XCTAssertEqual(stored.blocks, model.draft.blocks)
    }

    func testDropPresetAndBlockSorting() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let nav = try fixture.insert("nav")
        let footer = try fixture.insert("footer")
        XCTAssertFalse(WebsiteCanvasDrop.apply("https://example.com", to: .gap(1), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply("labs-website-preset:", to: .gap(1), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply("labs-website-preset:不存在", to: .gap(1), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(WebsiteDragPayload.preset("hero-split").string, to: .block(nav.id), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(WebsiteDragPayload.preset("hero-split").string, to: .gap(1), model: model))
        XCTAssertTrue(model.apply(.insertBlock(preset: "hero-split", at: 1)))
        let hero = try XCTUnwrap(model.selectedBlock)
        XCTAssertEqual(model.draft.blocks.map(\.id), [nav.id, hero.id, footer.id])
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(nav.id, toGap: 3, model: model))
        XCTAssertEqual(model.draft.blocks.map(\.id), [hero.id, footer.id, nav.id])
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(nav.id, toGap: 0, model: model))
        XCTAssertEqual(model.draft.blocks.map(\.id), [nav.id, hero.id, footer.id])
        XCTAssertFalse(WebsiteCanvasDrop.moveBlock(hero.id, toGap: 4, model: model))
        model.stage = .content
        XCTAssertFalse(WebsiteCanvasDrop.apply(WebsiteDragPayload.preset("text").string, to: .gap(3), model: model))
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(footer.id, toGap: 0, model: model))
        XCTAssertEqual(model.draft.blocks.first?.id, footer.id)
    }

    func testDropAssets() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let hero = try fixture.insert("hero-split")
        let gallery = try fixture.insert("gallery")
        let text = try fixture.insert("text")
        let image = try XCTUnwrap(hero.elements.first { $0.kind == .image })
        let group = try XCTUnwrap(gallery.elements.first { $0.kind == .items })
        let item = try XCTUnwrap(group.items.first)
        let assetA = try fixture.asset()
        let assetB = try fixture.asset(index: 1)
        let drop = WebsiteDragPayload.asset(assetA).string
        let imageTarget = WebsiteCanvasDrop.Target.image(block: hero.id, element: image.id)
        let itemTarget = WebsiteCanvasDrop.Target.item(block: gallery.id, element: group.id, item: item.id)
        XCTAssertFalse(WebsiteCanvasDrop.apply("asset:另一个项目/ast_0000000000000001", to: imageTarget, model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(drop, to: .gap(0), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(drop, to: .block(hero.id), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(drop, to: .image(block: hero.id, element: "el_不存在"), model: model))
        XCTAssertTrue(WebsiteCanvasDrop.apply(drop, to: imageTarget, model: model))
        XCTAssertEqual(model.selectedElement?.asset, assetA)
        XCTAssertTrue(WebsiteCanvasDrop.apply(assetB, to: itemTarget, model: model))
        XCTAssertEqual(model.selection.item, item.id)
        XCTAssertEqual(model.selectedElement?.items.first?.asset, assetB)
        model.stage = .content
        XCTAssertTrue(WebsiteCanvasDrop.apply(drop, to: .block(text.id), model: model))
        XCTAssertEqual(model.selectedBlock?.elements.count, text.elements.count + 1)
        XCTAssertEqual(model.selectedElement?.kind, .image)
        XCTAssertEqual(model.selectedElement?.asset, assetA)
        XCTAssertFalse(WebsiteCanvasDrop.apply(assetB, to: .block(text.id), model: model))
        model.undo()
        XCTAssertNil(model.selectedElement?.asset)
        model.undo()
        XCTAssertEqual(model.selectedBlock?.elements, text.elements)
    }

    func testItemProviderBridgesTextAndInternalReordering() async throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let nav = try fixture.insert("nav")
        let reference = try fixture.asset()
        let external = NSItemProvider(object: reference as NSString)
        XCTAssertTrue(WebsiteCanvasDrag.receive([external], type: .plainText, model: model) {
            WebsiteCanvasDrop.apply($0, to: .block(nav.id), model: model)
        })
        for _ in 0..<80 where model.selectedElement?.asset != reference { try await Task.sleep(for: .milliseconds(25)) }
        let block = try XCTUnwrap(model.block(nav.id))
        XCTAssertEqual(model.selectedElement?.asset, reference)
        let element = try XCTUnwrap(block.elements.last)
        let local = WebsiteCanvasDrag.provider(element.id, type: WebsiteCanvasDrag.element)
        XCTAssertFalse(WebsiteCanvasDrag.receive([local], type: .plainText, model: model) { _ in
            XCTFail("内部排序载荷不应被识别为公开的文本载荷")
        })
        XCTAssertTrue(WebsiteCanvasDrag.receive([local], type: WebsiteCanvasDrag.element, model: model) {
            WebsiteCanvasDrop.moveElement($0, block: nav.id, toGap: 0, model: model)
        })
        for _ in 0..<80 where model.selectedBlock?.elements.first?.id != element.id { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(model.selectedBlock?.elements.first?.id, element.id)
    }

    func testReadOnlyDropAndKeyboardDoNotEdit() throws {
        let fixture = try WC05Fixture(test: self, writable: false)
        XCTAssertTrue(fixture.model.readOnly)
        XCTAssertFalse(WebsiteCanvasDrop.apply(WebsiteDragPayload.preset("nav").string, to: .gap(0), model: fixture.model))
        XCTAssertFalse(WebsiteCanvasKey.delete.perform(on: fixture.model))
        XCTAssertTrue(fixture.model.draft.blocks.isEmpty)
    }

    func testKeyMappingAndNativeTextInputExclusion() {
        let cases: [(UInt16, String?, NSEvent.ModifierFlags, WebsiteCanvasKey)] = [
            (51, nil, [], .delete), (117, nil, [.function], .delete), (2, "d", .command, .duplicate),
            (6, "z", .command, .undo), (6, "Z", [.command, .shift], .redo),
            (126, nil, [.numericPad], .previous), (125, nil, [], .next)
        ]
        for (code, text, modifiers, key) in cases {
            XCTAssertEqual(WebsiteCanvasKey(code: code, characters: text, modifiers: modifiers, editingText: false), key)
            XCTAssertNil(WebsiteCanvasKey(code: code, characters: text, modifiers: modifiers, editingText: true))
        }
        XCTAssertNil(WebsiteCanvasKey(code: 6, characters: "z", modifiers: [.command, .option], editingText: false))
        XCTAssertNil(WebsiteCanvasKey(code: 125, characters: nil, modifiers: .shift, editingText: false))
    }

    func testKeyboardActionsOnModel() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let nav = try fixture.insert("nav")
        let hero = try fixture.insert("hero-split")
        model.select(block: nil)
        XCTAssertTrue(WebsiteCanvasKey.next.perform(on: model))
        XCTAssertEqual(model.selection.block, nav.id)
        XCTAssertTrue(WebsiteCanvasKey.next.perform(on: model))
        XCTAssertEqual(model.selection.block, hero.id)
        XCTAssertTrue(WebsiteCanvasKey.duplicate.perform(on: model))
        XCTAssertEqual(model.draft.blocks.count, 3)
        XCTAssertTrue(WebsiteCanvasKey.undo.perform(on: model))
        XCTAssertEqual(model.draft.blocks.count, 2)
        XCTAssertTrue(WebsiteCanvasKey.redo.perform(on: model))
        XCTAssertEqual(model.draft.blocks.count, 3)
        let heading = try XCTUnwrap(hero.elements.first { $0.kind == .heading })
        model.select(block: hero.id, element: heading.id)
        XCTAssertTrue(WebsiteCanvasKey.delete.perform(on: model))
        XCTAssertFalse(model.selectedBlock?.elements.contains(heading) ?? true)
        XCTAssertTrue(WebsiteCanvasKey.previous.perform(on: model))
        XCTAssertEqual(model.selection, WebsiteSelection(block: nav.id))
        XCTAssertTrue(WebsiteCanvasKey.delete.perform(on: model))
        XCTAssertEqual(model.draft.blocks.count, 2)
        model.select(block: hero.id)
        XCTAssertTrue(WebsiteCanvasKey.delete.perform(on: model))
        XCTAssertTrue(WebsiteCanvasKey.delete.perform(on: model))
        XCTAssertEqual(model.selection, WebsiteSelection())
    }

    func testResponsiveGeometryMatchesLayoutTable() {
        let desktop = WebsiteBoardLayout(layout: .init(arrangement: .split, columns: 6), viewport: 1440)
        let mobile = WebsiteBoardLayout(layout: desktop.layout, viewport: 375)
        XCTAssertEqual(desktop.contentWidth, 1120)
        XCTAssertEqual(desktop.padding, 64)
        XCTAssertEqual(desktop.mediaGap, 40)
        XCTAssertEqual(desktop.splitWidth, 540)
        XCTAssertEqual(mobile.contentWidth, 343)
        XCTAssertEqual(mobile.padding, 40)
        XCTAssertEqual(mobile.mediaGap, 18)
        for display in ItemsDisplay.allCases {
            XCTAssertEqual(desktop.columns(for: display), display == .list || display == .faq ? 1 : 6)
            XCTAssertEqual(mobile.columns(for: display), [.logos, .metrics, .gallery].contains(display) ? 2 : 1)
        }
    }
}
