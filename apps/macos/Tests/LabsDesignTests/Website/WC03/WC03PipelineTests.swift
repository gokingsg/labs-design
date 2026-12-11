import LabsProjectStore
import LabsWebsiteCore
import LabsWebsiteRender
import XCTest
@testable import LabsDesign

private enum WC03FixtureValidator: WebsiteValidating {
    static func issues(_ draft: WebsiteDraft, availableAssets: Set<String>) -> [WebsiteIssue] {
        if draft.blocks.isEmpty {
            return (1...4).map { WebsiteIssue(block: "", severity: .error, message: "测试缺项 \($0)") }
        }
        let refs = draft.blocks.flatMap(\.elements).compactMap(\.asset)
        return refs.filter { !availableAssets.contains($0) }.map {
            WebsiteIssue(block: "", severity: .error, message: "测试素材不可用：\($0)")
        } + [WebsiteIssue(block: "", severity: .warning, message: "测试警告不阻断")]
    }
    static func isValidHref(_ href: String) -> Bool { true }
}

private enum WC03FixtureBuilder: SiteBuilding {
    static func files(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                      resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        let sources = draft.blocks.flatMap(\.elements).compactMap(\.asset).compactMap(resolveAsset)
        return SiteFiles(html: "<!doctype html><section data-block>测试夹具</section>", css: "body{margin:0}",
                         assets: sources.map { SiteAssetFile(source: $0, path: "assets/\($0.assetID).\($0.fileExtension)") }, notes: [])
    }
}

@MainActor private final class WC03RendererDouble: WebsiteRendering {
    var calls: [[Int]] = []
    var throwsAt: Int?
    var failedAt: Int?
    var hook: (Int) async -> Void = { _ in }

    func render(siteFolder: URL, widths: [Int]) async throws -> WebsiteRenderOutput {
        calls.append(widths)
        XCTAssertTrue(FileManager.default.fileExists(atPath: siteFolder.appendingPathComponent("index.html").path))
        var result = WebsiteRenderOutput(checks: [], screenshots: [:], pageHeights: [:], warnings: [])
        for width in widths {
            await hook(width)
            if width == throwsAt { throw WebsiteError("测试渲染出错。") }
            let success = width != failedAt
            if success {
                let name = WebsiteVersionRecord.screenshotName(width: width)
                try WC03Fixture.image.write(to: siteFolder.appendingPathComponent(name))
                result.screenshots[width] = name
                result.pageHeights[width] = 1
            }
            result.checks += WebsiteCheck.Kind.allCases.filter { $0 != .content }.map {
                WebsiteCheck(kind: $0, width: width, passed: success, detail: "测试替身")
            }
        }
        return result
    }
}

final class WC03PipelineTests: XCTestCase {
    private func draft(asset: String? = nil) -> WebsiteDraft {
        WebsiteDraft(blocks: [WebsiteBlock(id: "blk_00000001", preset: "text", name: "测试区块", layout: BlockLayout(),
                                          elements: [BlockElement(id: "el_00000002", kind: .image, asset: asset)])])
    }

    @MainActor private func pipeline(_ store: WC03StoreDouble, _ renderer: WC03RendererDouble) -> WebsitePipeline {
        WebsitePipeline(store: store, renderer: renderer, validator: WC03FixtureValidator.self, builder: WC03FixtureBuilder.self)
    }

    @MainActor func testCommitsSnapshotCopiesImageAndReportsProgress() async throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let collection = try AssetCollection(root: fixture.root)
        let asset = try collection.add(AssetDraft(payload: .data(WC03Fixture.image), mime: "image/png", suggestedName: "测试图片",
                                                 origin: .upload(filename: nil), mock: true)).record
        let draft = draft(asset: "asset:fixture/\(asset.id)")
        let store = WC03StoreDouble(), renderer = WC03RendererDouble()
        var progress: [WebsiteRenderProgress] = []
        let result = try await pipeline(store, renderer).generate(draft, project: fixture.project) { progress.append($0) }
        XCTAssertEqual(progress, [.validating, .building, .writing, .rendering(width: 1440), .rendering(width: 375), .committing])
        XCTAssertEqual(store.committed, [result])
        XCTAssertTrue(store.discarded.isEmpty)
        XCTAssertEqual(result.snapshot, draft)
        XCTAssertEqual(result.style, "green")
        XCTAssertEqual(result.widths, [1440, 375])
        XCTAssertEqual(result.checks.filter { $0.kind == .content && $0.passed }.map(\.width), [1440, 375])
        XCTAssertEqual(result.checks.count, 12)
        XCTAssertTrue(result.exportable)
        let folder = fixture.root.appendingPathComponent(result.folder)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("assets/\(asset.id).png")), WC03Fixture.image)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("css/site.css"), encoding: .utf8), "body{margin:0}")
    }

    @MainActor func testValidationStopsBeforeReservationAndRendering() async throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), renderer = WC03RendererDouble()
        var progress: [WebsiteRenderProgress] = []
        do {
            _ = try await pipeline(store, renderer).generate(WebsiteDraft(), project: fixture.project) { progress.append($0) }
            XCTFail("空草稿不应生成")
        } catch {
            let message = (error as? WebsiteError)?.message ?? ""
            for number in 1...3 { XCTAssertTrue(message.contains("测试缺项 \(number)")) }
            XCTAssertFalse(message.contains("测试缺项 4"))
        }
        XCTAssertEqual(progress, [.validating])
        XCTAssertTrue(store.reserved.isEmpty)
        XCTAssertTrue(renderer.calls.isEmpty)
    }

    @MainActor func testCrossProjectAndNonImageAssetsAreUnavailable() async throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let collection = try AssetCollection(root: fixture.root)
        let html = try collection.add(AssetDraft(payload: .data(Data("测试网页".utf8)), mime: "text/html", suggestedName: "测试网页",
                                                origin: .upload(filename: nil), mock: true)).record
        let image = try collection.add(AssetDraft(payload: .data(WC03Fixture.image), mime: "image/png", suggestedName: "测试图片",
                                                 origin: .upload(filename: nil), mock: true)).record
        let store = WC03StoreDouble(), renderer = WC03RendererDouble()
        for reference in ["asset:fixture/\(html.id)", "asset:other/\(image.id)"] {
            do {
                _ = try await pipeline(store, renderer).generate(draft(asset: reference), project: fixture.project) { _ in }
                XCTFail("该引用不应进入渲染")
            } catch { XCTAssertTrue(error.localizedDescription.contains(reference)) }
        }
        XCTAssertTrue(renderer.calls.isEmpty)
    }

    @MainActor func testRenderingAndCommitErrorsDiscardReservedFolder() async throws {
        for renderThrows in [true, false] {
            let fixture = try WC03Fixture(); defer { fixture.remove() }
            let store = WC03StoreDouble(), renderer = WC03RendererDouble()
            if renderThrows { renderer.throwsAt = 375 } else { store.rejectCommit = true }
            do {
                _ = try await pipeline(store, renderer).generate(draft(), project: fixture.project) { _ in }
                XCTFail("失败不应返回版本")
            } catch {
                XCTAssertEqual(error as? WebsiteError, WebsiteError(renderThrows ? "测试渲染出错。" : "测试：保存版本失败。"))
            }
            XCTAssertEqual(store.discarded, store.reserved)
            let slot = try XCTUnwrap(store.reserved.first)
            XCTAssertFalse(FileManager.default.fileExists(atPath: slot.temporaryURL.path))
            XCTAssertTrue(store.committed.isEmpty)
        }
    }

    @MainActor func testReportedWidthFailureKeepsDiagnosticsAndBlocksExport() async throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), renderer = WC03RendererDouble()
        renderer.failedAt = 1440
        let record = try await pipeline(store, renderer).generate(draft(), project: fixture.project) { _ in }
        XCTAssertEqual(record.widths, [375])
        XCTAssertEqual(record.checks.filter { !$0.passed }.map(\.width), Array(repeating: 1440, count: 5))
        XCTAssertFalse(record.exportable)
    }

    @MainActor func testRejectsConcurrentGenerationAcrossInstances() async throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), renderer = WC03RendererDouble()
        var pending: CheckedContinuation<Void, Never>?
        renderer.hook = { width in
            if width == 1440 { await withCheckedContinuation { pending = $0 } }
        }
        let first = Task { try await pipeline(store, renderer).generate(draft(), project: fixture.project) { _ in } }
        for _ in 0..<500 where pending == nil { try await Task.sleep(for: .milliseconds(10)) }
        let resume = try XCTUnwrap(pending)
        do {
            _ = try await pipeline(store, WC03RendererDouble()).generate(draft(), project: fixture.project) { _ in }
            XCTFail("同一项目不应并行生成")
        } catch { XCTAssertEqual(error as? WebsiteError, WebsiteError("该项目正在生成，请稍候。")) }
        resume.resume()
        _ = try await first.value
        XCTAssertEqual(store.reserved.count, 1)
        XCTAssertEqual(store.committed.count, 1)
    }
}
