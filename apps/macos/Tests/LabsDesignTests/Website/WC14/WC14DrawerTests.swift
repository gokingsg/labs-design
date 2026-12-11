import AppKit
import LabsWebsiteCore
import UniformTypeIdentifiers
import XCTest
@testable import LabsDesign

@MainActor
final class WC14DrawerTests: XCTestCase {
    func testStageRailAndNavigation() throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        XCTAssertEqual(model.drawerPanels, [.blocks, .references])
        XCTAssertEqual(model.drawerPanels.map(\.title), ["模块", "参考"])
        XCTAssertEqual(model.drawer, .blocks)
        model.drawer = .references
        WebsiteSourceFlow.showAssets(model)
        XCTAssertEqual(model.stage, .content)
        XCTAssertEqual(model.drawerPanels, [.assets, .references])
        XCTAssertEqual(model.drawer, .assets)
        model.stage = .design
        XCTAssertEqual(model.drawerPanels, [.styles, .assets])
        XCTAssertEqual(model.drawer, .styles)
        WebsiteSourceFlow.showReferences(model)
        XCTAssertEqual(model.stage, .content)
        XCTAssertEqual(model.drawer, .references)
        model.stage = .delivery
        XCTAssertTrue(model.drawerPanels.isEmpty)
        XCTAssertNil(model.drawer)
    }

    func testURLNormalizationAndCaptureGates() throws {
        XCTAssertEqual(try WebsiteSourceFlow.normalize(" example.com/design \n").absoluteString, "https://example.com/design")
        XCTAssertEqual(try WebsiteSourceFlow.normalize("http://example.org").absoluteString, "http://example.org")
        for input in ["", "不是网址", "ftp://example.org", "file:///tmp/site", "http://127.0.0.1", "https://user:pass@example.org"] {
            XCTAssertThrowsError(try WebsiteSourceFlow.normalize(input), input)
        }
        let absent = try WC06Fixture()
        defer { absent.clean() }
        XCTAssertEqual(WebsiteSourceFlow.captureUnavailable(absent.model), "网页来源采集尚未接入。")
        absent.model.close()
        XCTAssertEqual(WebsiteSourceFlow.captureUnavailable(absent.model), "请先选择项目。")
        let locked = try WC14Fixture(writable: false)
        defer { locked.base.clean() }
        XCTAssertEqual(WebsiteSourceFlow.captureUnavailable(locked.model), "当前项目为只读。")
        locked.model.stage = .content
        WebsiteSourceFlow.startBasic(locked.model)
        WebsiteSourceFlow.startBlank(locked.model)
        XCTAssertEqual(locked.model.stage, .content)
        XCTAssertTrue(locked.model.draft.blocks.isEmpty)
    }

    func testReferenceCaptureSuccessFailureDismissAndCancellation() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        model.drawer = .references
        let result = try await fixture.capture(" example.com/design ")
        let first = try XCTUnwrap(result)
        XCTAssertEqual(fixture.capturer.lastURL?.absoluteString, "https://example.com/design")
        XCTAssertEqual(fixture.capturer.steps.map(WebsiteSourceCaptureForm.progressLabel),
                       ["1/4 · 打开网页", "2/4 · 抓取页面", "3/4 · 提取素材", "4/4 · 保存来源"])
        XCTAssertEqual(model.sourceState, .idle)
        XCTAssertEqual(model.sources, [first])
        XCTAssertEqual(model.drawer, .references)
        XCTAssertTrue(model.draft.blocks.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: model.project!.root.appendingPathComponent("抓取").path))

        fixture.capturer.outcome = .failure
        let failed = try await fixture.capture()
        XCTAssertNil(failed)
        XCTAssertEqual(model.sourceState, .failed("测试示例：网页访问超时。"))
        model.clearSourceFailure()
        XCTAssertEqual(model.sourceState, .idle)

        fixture.capturer.outcome = .waitForCancellation
        let capture = Task { try await fixture.capture() }
        defer { model.cancelSourceCapture() }
        try await fixture.waitForCapture()
        XCTAssertFalse(model.canCaptureSources)
        XCTAssertEqual(WebsiteSourceFlow.captureUnavailable(model), "正在采集网页。")
        model.cancelSourceCapture()
        let cancelled = try await capture.value
        XCTAssertNil(cancelled)
        XCTAssertEqual(model.sourceState, .idle)
        XCTAssertEqual(model.sources, [first])
    }

    func testInitialDraftConfirmationAndUndo() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        let result = try await fixture.capture()
        let id = try XCTUnwrap(result).record.id
        XCTAssertNil(WebsiteSourceReplacement.request(id, in: model), "空草稿直接生成")
        XCTAssertEqual(model.draft.blocks.first?.preset, "hero-split")
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)

        XCTAssertTrue(model.apply(.insertBlock(preset: "nav", at: 0)))
        let original = model.draft.blocks
        let request = try XCTUnwrap(WebsiteSourceReplacement.request(id, in: model))
        XCTAssertEqual(request.message, "替换当前 1 个区块？可以撤销。")
        XCTAssertEqual(model.draft.blocks, original, "未确认或取消时不替换")
        XCTAssertTrue(request.confirm(in: model))
        XCTAssertEqual(model.draft.blocks.first?.elements.first { $0.kind == .heading }?.text, "让城市与设计相遇")
        model.undo()
        XCTAssertEqual(model.draft.blocks, original)
        model.apply(.renameBlock(original[0].id, name: "已编辑"))
        XCTAssertFalse(request.confirm(in: model), "确认期间改了草稿，旧确认不再生效")
    }

    func testFourMaterialPagesFilterAndSearch() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        let firstCapture = try await fixture.capture()
        let first = try XCTUnwrap(firstCapture)
        let secondCapture = try await fixture.capture("example.org/exhibit")
        let second = try XCTUnwrap(secondCapture)
        XCTAssertEqual(WebsiteAssetsPanel.Page.allCases.map(\.rawValue), ["文案", "图标", "图片", "配色"])
        let all = WebsiteSourceMaterials(model.sources, sourceID: nil)
        // 两个来源有 4 条同角色同文字，全部来源时只列一次（集成修订）。
        XCTAssertEqual(all.texts("").flatMap(\.entries).count, 6)
        XCTAssertEqual(all.texts(" 城市 ").map(\.title), ["标题"])
        XCTAssertEqual(all.texts("VISIT").map(\.title), ["按钮"])
        XCTAssertTrue(all.texts("不存在的搜索").isEmpty)
        XCTAssertEqual(Set(all.icons.map(\.id)).count, 4, "各来源内条目可重名，但视图标识不能冲突")
        XCTAssertEqual(all.images.count, 4)
        XCTAssertEqual(all.palettes, [second, first])
        let filtered = WebsiteSourceMaterials(model.sources, sourceID: first.record.id)
        XCTAssertEqual(filtered.texts("城市").flatMap(\.entries).map(\.item.text), ["让城市与设计相遇"])
        XCTAssertEqual(filtered.icons.map(\.source), [first, first])
        XCTAssertEqual(filtered.images.map(\.source), [first, first])
        XCTAssertEqual(filtered.palettes, [first])
        XCTAssertEqual(filtered.palettes.first?.kit.colors.count, 5)

        let iconReference = try XCTUnwrap(model.importSourceImage(source: first.record.id, item: "ico_1"))
        let imageReference = try XCTUnwrap(model.importSourceImage(source: first.record.id, item: "img_1"))
        XCTAssertEqual(model.image(for: iconReference)?.record.mime, "image/png")
        XCTAssertEqual(model.image(for: imageReference)?.record.origin, .capture(url: first.record.finalURL))
        XCTAssertTrue(model.deleteSource(first.record.id))
        XCTAssertNotNil(model.image(for: imageReference))
        XCTAssertEqual(WebsiteSourceMaterials(model.sources, sourceID: first.record.id).sources, [second])
    }

    func testDragProvidersExposePlainTextAndInternalAssetType() async {
        let id = "src_00000001"
        for (kind, item) in [(WebsiteDragPayload.SourceItemKind.text, "txt_1"), (.icon, "ico_2"), (.image, "img_1")] {
            let payload = WebsiteDragPayload.source(sourceID: id, kind: kind, item: item)
            let provider = WebsiteDrawerDrag.provider(payload)
            let text: String? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: NSString.self) { value, _ in continuation.resume(returning: value as? String) }
            }
            XCTAssertEqual(text, "labs-website-source:\(id)/\(kind.rawValue)/\(item)")
            XCTAssertEqual(text.flatMap(WebsiteDragPayload.init), payload)
            XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.asset.identifier))
            XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.preset.identifier))
        }
    }

    func testNearestStyleUsesWeightedPaletteAndStableTieOrder() throws {
        let template = try XCTUnwrap(SiteStyles.all.first)
        func style(_ id: String, _ color: String, palette: Bool = true) -> SiteStyle {
            var style = template
            style.id = id
            style.colors = [palette ? "#00FF00" : color]
            style.palette = palette ? ["primary": color] : nil
            return style
        }
        let styles = [style("blue", "#0000FF"), style("near", "#F00000", palette: false),
                      style("exact", "#FF0000"), style("tie", "#FF0000")]
        let colors = [SourceColor(hex: "#FF0000", role: .background, share: 0.9),
                      SourceColor(hex: "#0000FF", role: .accent, share: 0.1)]
        XCTAssertEqual(WebsitePaletteMatch.nearest(to: colors, in: styles).map(\.id), ["exact", "tie", "near"])
        XCTAssertEqual(WebsitePaletteMatch.nearest(to: [colors[1]], in: styles).first?.id, "blue")
        XCTAssertEqual(WebsitePaletteMatch.nearest(to: colors).count, 3)
        XCTAssertTrue(WebsitePaletteMatch.nearest(to: [.init(hex: "无效", role: .text, share: 0.5)]).isEmpty)
    }

    func testStartEntriesAndCaptureOnlyFallback() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        model.stage = .content
        WebsiteSourceFlow.startBlank(model)
        XCTAssertEqual(model.stage, .wireframe)
        XCTAssertEqual(model.drawer, .blocks)
        XCTAssertTrue(model.draft.blocks.isEmpty)
        XCTAssertFalse(model.canUndo)
        WebsiteSourceFlow.startBasic(model)
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["nav", "hero-split", "metrics", "steps", "faq", "cta", "footer"])
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)
        XCTAssertFalse(model.canUndo)
        let sourced = try await fixture.capture(mode: .start)
        XCTAssertNotNil(sourced)
        XCTAssertEqual(model.draft.blocks.first?.preset, "hero-split")
        XCTAssertEqual(model.drawer, .blocks)
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)

        let noInferrer = try WC14Fixture(inference: false)
        defer { noInferrer.base.clean() }
        let capturedOnly = try await noInferrer.capture(mode: .start)
        XCTAssertNotNil(capturedOnly)
        XCTAssertEqual(noInferrer.model.drawer, .references)
        XCTAssertTrue(noInferrer.model.draft.blocks.isEmpty)
    }

    func testStartNeverOverwritesDraftWhileCapturing() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        fixture.capturer.outcome = .waitForRelease
        let capture = Task { try await fixture.capture(mode: .start) }
        defer { model.cancelSourceCapture() }
        try await fixture.waitForCapture()
        model.apply(.insertBlock(preset: "nav", at: 0))
        let draft = model.draft.blocks
        fixture.capturer.release()
        let result = try await capture.value
        XCTAssertNotNil(result)
        XCTAssertEqual(model.draft.blocks, draft)
        XCTAssertEqual(model.drawer, .references)
    }
}
