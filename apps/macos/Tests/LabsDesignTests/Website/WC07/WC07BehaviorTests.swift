import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor final class WC07ContentTests: XCTestCase {
    func testFieldMapping() async {
        typealias Key = WebsiteContentField.Key
        let element: [LabsWebsiteCore.ElementKind: [Key]] = [
            .eyebrow: [.text], .heading: [.text], .text: [.text], .button: [.text, .href],
            .image: [.asset, .alt], .items: [], .links: [], .divider: []
        ]
        for kind in LabsWebsiteCore.ElementKind.allCases { XCTAssertEqual(WebsiteContentField.element(kind).map(\.id), element[kind]) }
        let item: [ItemsDisplay: [Key]] = [
            .cards: [.title, .text, .asset, .href], .list: [.title, .text, .asset], .metrics: [.meta, .title],
            .steps: [.meta, .title, .text], .faq: [.title, .text], .logos: [.asset, .alt], .gallery: [.asset, .alt]
        ]
        for display in ItemsDisplay.allCases { XCTAssertEqual(WebsiteContentField.item(.items, display: display).map(\.id), item[display]) }
        XCTAssertEqual(WebsiteContentField.item(.links, display: nil).map(\.id), [.title, .href])
        XCTAssertEqual(WebsiteContentField.item(.links, display: nil).first?.limit, WebsiteLimits.labelLength)
        XCTAssertEqual(WebsiteContentField.element(.heading).first?.limit, WebsiteLimits.headingLength)
        XCTAssertEqual(WebsiteContentField.element(.text).first?.multiline, true)
        XCTAssertEqual(WebsiteContentField.item(.items, display: .faq).map(\.title), ["问题", "回答"])
    }

    func testDebounceCoalescesFieldsIntoOneUndo() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let content = WebsiteContentEdits(delay: .milliseconds(50))
        let fields = WebsiteContentField.element(.button)
        let target = WebsiteContentTarget(block: f.blockID, element: f.buttonID)
        let original = f.model.draft
        content.input("报", field: fields[0], at: target, model: f.model)
        content.input("报名", field: fields[0], at: target, model: f.model)
        content.input("https://example.com/signup", field: fields[1], at: target, model: f.model)
        XCTAssertFalse(f.model.canUndo)
        XCTAssertEqual(content.value(fields[0], at: target, model: f.model), "报名")
        let deadline = ContinuousClock.now + .seconds(5)
        while !f.model.canUndo && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(f.model.canUndo)
        XCTAssertEqual(f.model.selectedBlock?.elements.first { $0.id == f.buttonID }?.text, "报名")
        XCTAssertEqual(f.model.selectedBlock?.elements.first { $0.id == f.buttonID }?.href, "https://example.com/signup")
        XCTAssertEqual(f.model.selection.element, nil)
        f.model.undo()
        XCTAssertTrue(f.model.draft.sameDesign(as: original))
        XCTAssertFalse(f.model.canUndo)
    }

    func testLinkFeedbackAndIssueFocus() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let content = WebsiteContentEdits()
        let field = WebsiteContentField.element(.button)[1]
        let target = WebsiteContentTarget(block: f.blockID, element: f.buttonID)
        XCTAssertTrue(field.problem("https://")?.contains("格式不正确") == true)
        XCTAssertNil(field.problem("#agenda"))
        XCTAssertNil(field.problem("mailto:team@example.com"))
        XCTAssertNotNil(field.problem(String(repeating: "a", count: WebsiteLimits.hrefLength + 1)))
        content.input("错误地址", field: field, at: target, model: f.model)
        content.flush(f.model)
        XCTAssertEqual(content.value(field, at: target, model: f.model), "错误地址")
        XCTAssertFalse(f.model.canUndo)
        let issue = try XCTUnwrap(f.model.issues.first { $0.element == f.imageID })
        f.model.stage = .design
        f.model.focus(issue)
        XCTAssertEqual(f.model.stage, .content)
        XCTAssertEqual(f.model.selectedElement?.id, f.imageID)
        XCTAssertEqual(f.model.selectedBlock?.id, f.blockID)
    }

    func testItemEditingAndProjectImages() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let images = f.model.images
        XCTAssertEqual(images.count, 2)
        XCTAssertEqual(WebsiteProjectImagePicker.filtered(images, by: .group("主视觉"), search: "视觉").map(\.reference), [f.imageReference])
        XCTAssertEqual(WebsiteProjectImagePicker.filtered(images, by: .ungrouped, search: "展览").map(\.record.name), ["展览备选"])
        XCTAssertEqual(WebsiteProjectImagePicker.dropReference(f.imageReference, images: images), f.imageReference)
        XCTAssertNil(WebsiteProjectImagePicker.dropReference("asset:other/ast_0123456789abcdef", images: images))
        XCTAssertNil(WebsiteProjectImagePicker.dropReference("labs-website-preset:cta", images: images))
        XCTAssertTrue(f.model.apply(.addItem(block: f.blockID, element: f.groupID, at: nil)))
        let item = try XCTUnwrap(f.model.selection.item)
        let target = WebsiteContentTarget(block: f.blockID, element: f.groupID, item: item)
        let edits = WebsiteContentEdits()
        let digits = WebsiteContentField.item(.items, display: .metrics)[0]
        edits.input("120", field: digits, at: target, model: f.model)
        XCTAssertTrue(f.model.apply(.moveItem(block: f.blockID, element: f.groupID, item: item, to: 0)))
        edits.flush(f.model)
        XCTAssertEqual(f.model.selectedElement?.items.first?.id, item)
        XCTAssertEqual(f.model.selectedElement?.items.first?.meta, "120")
        XCTAssertTrue(f.model.apply(.removeItem(block: f.blockID, element: f.groupID, item: item)))
        XCTAssertEqual(f.model.selectedElement?.items.count, 1)
        let media = WebsiteContentTarget(block: f.blockID, element: f.imageID)
        edits.setImage(nil, at: media, model: f.model)
        XCTAssertNil(f.model.selectedBlock?.elements.first { $0.id == f.imageID }?.asset)
        edits.setImage(f.imageReference, at: media, model: f.model)
        XCTAssertEqual(f.model.selectedBlock?.elements.first { $0.id == f.imageID }?.asset, f.imageReference)
    }
}

@MainActor final class WC07DesignDeliveryTests: XCTestCase {
    func testVersionStatesAndConfirmedRestore() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let model = f.model
        func state() -> WebsiteDesignStage.State { WebsiteDesignStage.state(current: model.currentVersion, versions: model.versions) }
        XCTAssertEqual(state(), .noVersion)
        f.pipeline.failGeneration = true
        await model.generate()
        XCTAssertEqual(model.renderState, .failed("测试替身：渲染中断。"))
        XCTAssertEqual(state(), .noVersion)
        f.pipeline.failGeneration = false
        await model.generate()
        let version = try XCTUnwrap(model.currentVersion)
        XCTAssertEqual(state(), .current)
        XCTAssertTrue(model.apply(.renameBlock(f.blockID, name: "已修改")))
        XCTAssertEqual(state(), .stale)
        var request = WebsiteRestoreRequest()
        request.request(version, model: model)
        XCTAssertEqual(state(), .stale)
        request.cancel()
        request.confirm(model: model)
        XCTAssertEqual(state(), .stale)
        request.request(version, model: model)
        request.confirm(model: model)
        XCTAssertEqual(state(), .current)
        XCTAssertEqual(model.currentVersion?.id, version.id)
        model.undo()
        XCTAssertEqual(state(), .stale)
    }

    func testGateCompletenessAndStaleness() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        await f.model.generate()
        let version = try XCTUnwrap(f.model.currentVersion)
        func gate(_ version: WebsiteVersionRecord?, matches: Bool = true, writable: Bool = true) -> WebsiteDeliveryGate {
            WebsiteDeliveryGate(version: version, matchesDraft: matches, writable: writable)
        }
        XCTAssertTrue(gate(version).canExport)
        XCTAssertFalse(gate(nil, matches: false).canExport)
        XCTAssertFalse(gate(version, matches: false).canExport)
        XCTAssertFalse(gate(version, writable: false).canExport)
        var invalid = version
        invalid.widths = [WebsiteWidths.desktop]
        XCTAssertFalse(gate(invalid).canExport)
        XCTAssertFalse(gate(invalid).rendered(WebsiteWidths.mobile))
        invalid.widths = WebsiteWidths.all + [1024]
        XCTAssertFalse(gate(invalid).canExport)
        XCTAssertEqual(gate(invalid).blockers, invalid.exportBlockers)
        invalid = version
        invalid.checks.removeLast()
        XCTAssertFalse(gate(invalid).checksPass(WebsiteWidths.mobile))
        XCTAssertFalse(gate(invalid).canExport)
        invalid = version
        invalid.checks[0].passed = false
        XCTAssertFalse(gate(invalid).checksPass(WebsiteWidths.desktop))
        XCTAssertFalse(gate(invalid).canExport)
    }

    func testExportUpdatesRecordsAfterSuccessAndFailure() async throws {
        for blocked in [false, true] {
            let f = try WC07Fixture(blockedExport: blocked)
            defer { f.dispose() }
            XCTAssertNil(WebsiteDeliveryActions.export(model: f.model))
            await f.model.generate()
            XCTAssertTrue(f.model.exports.isEmpty)
            let url = WebsiteDeliveryActions.export(model: f.model)
            let record = try XCTUnwrap(f.model.exports.first)
            XCTAssertEqual(record.status, blocked ? .blocked : .ok)
            XCTAssertEqual(record.error, blocked ? "测试替身：渲染文件缺失。" : nil)
            if blocked {
                XCTAssertNil(url)
                XCTAssertEqual(f.model.lastError, record.error)
            } else {
                XCTAssertEqual(url?.lastPathComponent, "设计开放日-网站-v1.zip")
            }
            XCTAssertTrue(f.model.apply(.renameBlock(f.blockID, name: "修改草稿")))
            XCTAssertNil(WebsiteDeliveryActions.export(model: f.model))
            XCTAssertEqual(f.model.exports.count, 1)
        }
    }

    func testScreenshotAssetOriginsAndDeduplication() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        await f.model.generate()
        let version = try XCTUnwrap(f.model.currentVersion)
        let records = try WebsiteDeliveryActions.saveScreenshots(project: f.project, version: version)
        XCTAssertEqual(records.count, 2)
        for (width, record) in zip(WebsiteWidths.all, records) {
            XCTAssertEqual(record.origin, .website(projectID: f.project.id, version: version.version,
                                                  artifact: WebsiteVersionRecord.screenshotName(width: width)))
            XCTAssertTrue(record.path.hasPrefix("素材/选用/"))
        }
        let repeatSave = try WebsiteDeliveryActions.saveScreenshots(project: f.project, version: version)
        XCTAssertEqual(records.map(\.id), repeatSave.map(\.id))
        f.model.refreshImages()
        XCTAssertEqual(f.model.images.count, 4)
    }

    func testNavigationPolicy() async throws {
        typealias Policy = WebsitePreviewNavigation
        func url(_ string: String) throws -> URL { try XCTUnwrap(URL(string: string)) }
        XCTAssertEqual(Policy.decision(for: try url("labs-site-preview://site/index.html#part"), userLink: true), .local("index.html"))
        XCTAssertEqual(Policy.decision(for: try url("labs-site-preview://site/css/site.css"), userLink: false), .local("css/site.css"))
        for address in ["https://example.com/", "http://example.com/", "mailto:team@example.com", "tel:+1234567"] {
            let link = try url(address)
            XCTAssertEqual(Policy.decision(for: link, userLink: true), .confirmExternal(link))
            XCTAssertEqual(Policy.decision(for: link, userLink: false), .reject)
        }
        for address in ["file:///outside/index.html", "javascript:alert(1)", "data:text/plain,hello", "ftp://example.com",
                        "labs-site-preview://site/%2e%2e/index.html", "labs-site-preview://other/index.html",
                        "labs-site-preview://site/assets/test.html", "labs-site-preview://site/index.html?query=1"] {
            XCTAssertEqual(Policy.decision(for: try url(address), userLink: true), .reject, address)
        }
    }
}
