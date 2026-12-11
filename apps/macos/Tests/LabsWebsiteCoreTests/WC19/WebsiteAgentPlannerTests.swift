import Foundation
import XCTest
import LabsWebsiteCore

final class WC19WebsiteAgentPlannerTests: XCTestCase {
    private let planner = WebsiteAgentPlanner()

    private func fixture() -> WebsiteAgentRequest {
        let source = WebsiteAgentSource(id: "src_00000001", title: "城市展览资料", url: "https://example.com/exhibit",
            kit: WebsiteSourceKit(
                texts: [SourceText(id: "txt_1", role: .heading, level: 1, text: "城市展览"),
                        SourceText(id: "txt_2", role: .body, text: "从街道与建筑认识城市。"),
                        SourceText(id: "txt_3", role: .navigation, text: "参观信息", href: "https://example.com/visit"),
                        SourceText(id: "txt_4", role: .caption, text: "展厅外观")],
                icons: [SourceIcon(id: "ico_1", file: "icons/fixture.svg", mime: "image/svg+xml", width: 24, height: 24, label: "地图")],
                images: [SourceImage(id: "img_1", file: "images/fixture.png", mime: "image/png", width: 640, height: 480, alt: "展厅", bytes: 80)],
                sections: [SourceSection(index: 0, tag: "header", hint: .hero, top: 0, height: 480,
                                         headings: ["txt_1"], texts: ["txt_2"], links: ["txt_3"])]))
        var ids = WebsiteIDGenerator.sequential()
        var block = BlockPresets.makeBlock("cards", ids: &ids)!
        block.elements[0].text = "原有标题"
        block.elements[1].items[0].title = "原有条目"
        block.elements[1].items[0].text = "原有正文"
        block.elements[1].items[0].meta = "原有附注"
        block.elements[1].items[0].href = "https://example.com/old"
        block.elements[1].items[0].alt = "原图说明"
        block.elements[1].items[0].asset = "asset:project/asset"
        let other = BlockPresets.makeBlock("text", ids: &ids)!
        return WebsiteAgentRequest(task: .generate(brief: "\n 城市展览官网 \t"), projectName: "城市展览 \"官网\"",
                                   instructions: "语气克制", style: SiteStyles.style("editorial"),
                                   draft: WebsiteDraft(blocks: [block, other]), source: source)
    }

    private func json(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func message(_ prompt: WebsiteAgentPrompt) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(prompt.user.utf8)) as? [String: Any])
    }

    private func parse(_ reply: String, request: WebsiteAgentRequest? = nil,
                       prompt: WebsiteAgentPrompt = .init(system: "", user: "")) throws -> WebsiteAgentResult {
        var ids = WebsiteIDGenerator.sequential(start: 100)
        return try planner.parse(reply, model: "fixture/test", prompt: prompt, request: request ?? fixture(), ids: &ids)
    }

    private func assertError<T>(_ code: WebsiteAgentError.Code, _ operation: @autoclosure () throws -> T,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try operation(), file: file, line: line) {
            let error = $0 as? WebsiteAgentError
            XCTAssertEqual(error?.code, code, file: file, line: line)
            XCTAssertFalse(error?.message.isEmpty ?? true, file: file, line: line)
        }
    }

    func testValidatesRequestAndTrimsBrief() throws {
        var request = fixture()
        for brief in [" \n\t", String(repeating: "城", count: WebsiteAgentLimits.brief + 1)] {
            request.task = .generate(brief: brief)
            assertError(.invalidRequest, try planner.prompt(for: request))
        }
        request.task = .generate(brief: " \n" + String(repeating: "城", count: WebsiteAgentLimits.brief) + " ")
        request.instructions = String(repeating: "短", count: WebsiteAgentLimits.instructions)
        XCTAssertNoThrow(try planner.prompt(for: request))
        request.instructions += "长"
        assertError(.invalidRequest, try planner.prompt(for: request))
        request.instructions = ""
        request.task = .fill(blocks: [request.draft.blocks[0].id, "blk_missing"])
        assertError(.invalidRequest, try planner.prompt(for: request))
        request.task = .fill(blocks: [])
        request.draft.blocks = []
        assertError(.invalidRequest, try planner.prompt(for: request))
    }

    func testGeneratePromptIncludesCatalogStyleAndSectionedSource() throws {
        let request = fixture()
        let prompt = try planner.prompt(for: request)
        let body = try message(prompt)
        XCTAssertEqual(body["task"] as? String, "generate")
        XCTAssertEqual(body["brief"] as? String, "城市展览官网")
        XCTAssertEqual(body["projectName"] as? String, request.projectName)
        XCTAssertEqual(body["instructions"] as? String, "语气克制")
        XCTAssertEqual(body["existingBlockNames"] as? [String], request.draft.blocks.map(\.name))
        let style = try XCTUnwrap(body["style"] as? [String: String])
        let expectedStyle = try XCTUnwrap(request.style)
        XCTAssertEqual(style, ["name": expectedStyle.name, "description": expectedStyle.description])
        let presets = try XCTUnwrap(body["presets"] as? [[String: Any]])
        XCTAssertEqual(presets.compactMap { $0["id"] as? String }, BlockPresets.all.map(\.id))
        XCTAssertEqual(presets.count, 15)
        let nav = try XCTUnwrap(presets.first)
        XCTAssertEqual(nav["name"] as? String, "导航栏")
        XCTAssertEqual(nav["description"] as? String, BlockPresets.preset("nav")?.summary)
        XCTAssertEqual(nav["elementKinds"] as? [String], ["heading", "links", "button"])
        let source = try XCTUnwrap(body["source"] as? [String: Any])
        XCTAssertEqual(source["title"] as? String, request.source?.title)
        XCTAssertEqual(source["url"] as? String, request.source?.url)
        let sections = try XCTUnwrap(source["sections"] as? [[String: Any]])
        XCTAssertEqual(sections.compactMap { $0["hint"] as? String }, ["hero", "ungrouped"])
        let texts = try XCTUnwrap(sections.first?["texts"] as? [[String: String]])
        XCTAssertEqual(texts.compactMap { $0["role"] }, ["heading", "body", "navigation"])
        XCTAssertEqual(texts.last, ["role": "navigation", "text": "参观信息", "href": "https://example.com/visit"])
        for (key, id, alt, width, height) in [("images", "img_1", "展厅", 640, 480), ("icons", "ico_1", "地图", 24, 24)] {
            let asset = try XCTUnwrap((source[key] as? [[String: Any]])?.first)
            XCTAssertEqual(asset["id"] as? String, id)
            XCTAssertEqual(asset["alt"] as? String, alt)
            XCTAssertEqual(asset["width"] as? Int, width)
            XCTAssertEqual(asset["height"] as? Int, height)
            XCTAssertNil(asset["file"])
        }
        for rule in ["Labs Design", "不得捏造组织名、评价、数字、联系方式或价格", "没有来源依据的链接留空", "图片或图标 id",
                     "语言跟随简述或来源", "不要返回代码、Markdown 或解释", "越界整次失败", "{\"blocks\":[{\"preset\":"] {
            XCTAssertTrue(prompt.system.contains(rule), rule)
        }
        XCTAssertTrue(prompt.notes.isEmpty)
    }

    func testFillPromptIncludesOnlyRequestedIDsAndCurrentFields() throws {
        var request = fixture()
        let first = request.draft.blocks[0]
        request.task = .fill(blocks: [first.id])
        let prompt = try planner.prompt(for: request)
        let body = try message(prompt)
        XCTAssertEqual(body["task"] as? String, "fill")
        XCTAssertEqual(body["brief"] as? String, "")
        XCTAssertNil(body["presets"])
        let blocks = try XCTUnwrap(body["blocks"] as? [[String: Any]])
        XCTAssertEqual(blocks.compactMap { $0["id"] as? String }, [first.id])
        XCTAssertEqual(blocks[0]["name"] as? String, first.name)
        XCTAssertEqual(blocks[0]["preset"] as? String, first.preset)
        let elements = try XCTUnwrap(blocks[0]["elements"] as? [[String: Any]])
        XCTAssertEqual(elements[0]["variant"] as? String, "h2")
        XCTAssertEqual(elements[0]["text"] as? String, "原有标题")
        XCTAssertEqual(elements[1]["kind"] as? String, "items")
        let items = try XCTUnwrap(elements[1]["items"] as? [[String: String]])
        XCTAssertEqual(items[0], ["id": first.elements[1].items[0].id, "title": "原有条目", "text": "原有正文",
                                  "meta": "原有附注", "href": "https://example.com/old", "alt": "原图说明"])
        XCTAssertTrue(prompt.system.contains("省略的字段表示不改"))
        XCTAssertTrue(prompt.system.contains("{\"blocks\":[{\"id\":"))
        request.task = .fill(blocks: [])
        request.source = nil
        let all = try message(planner.prompt(for: request))
        XCTAssertEqual((all["blocks"] as? [[String: Any]])?.count, 2)
        XCTAssertNil(all["source"])
    }

    func testTrimmingShortensBodyThenDropsOrdinaryBeforeLinks() throws {
        var request = fixture()
        let navigation = SourceText(id: "nav", role: .navigation, text: "参观", href: "https://example.com/visit")
        // 引号和换行会增加序列化长度，应以编码后的 JSON 衡量预算。
        let bodies = (0..<320).map { SourceText(id: "body\($0)", role: .body, text: String(repeating: "城\"\n", count: 200)) }
        request.source?.kit.texts = bodies + [navigation]
        let prompt = try planner.prompt(for: request)
        let texts = try sourceTexts(prompt)
        XCTAssertLessThanOrEqual(prompt.user.count, WebsiteAgentLimits.promptCharacters)
        XCTAssertTrue(prompt.notes.contains { $0.contains("正文较长") })
        XCTAssertTrue(prompt.notes.contains { $0.contains("普通文案较多") })
        XCTAssertGreaterThan(texts.count, 1)
        XCTAssertLessThan(texts.count, bodies.count + 1)
        XCTAssertEqual(texts.last?["href"], navigation.href)
        XCTAssertEqual(texts.first?["text"]?.count, 161)
    }

    func testTrimmingDropsLinksLastAndRejectsOversizeBase() throws {
        var request = fixture()
        let links = (0..<100).map { SourceText(id: "nav\($0)", role: .link, text: "参观\($0)",
                                               href: "https://example.com/" + String(repeating: "a", count: 900)) }
        request.source?.kit.texts = links + [SourceText(id: "body", role: .body, text: "正文")]
        let prompt = try planner.prompt(for: request)
        let texts = try sourceTexts(prompt)
        XCTAssertLessThanOrEqual(prompt.user.count, WebsiteAgentLimits.promptCharacters)
        XCTAssertTrue(prompt.notes.contains { $0.contains("导航及链接文案较多") })
        XCTAssertTrue(prompt.notes.contains { $0.contains("普通文案未提供") })
        XCTAssertGreaterThan(texts.count, 0)
        XCTAssertLessThan(texts.count, links.count)
        XCTAssertTrue(texts.allSatisfy { $0["role"] == "link" })
        XCTAssertEqual(texts.last?["text"], "参观\(texts.count - 1)")
        request.projectName = String(repeating: "城", count: WebsiteAgentLimits.promptCharacters)
        assertError(.invalidRequest, try planner.prompt(for: request))
        request.source = nil
        assertError(.invalidRequest, try planner.prompt(for: request))
    }

    private func sourceTexts(_ prompt: WebsiteAgentPrompt) throws -> [[String: String]] {
        let source = try XCTUnwrap(message(prompt)["source"] as? [String: Any])
        let sections = try XCTUnwrap(source["sections"] as? [[String: Any]])
        return sections.flatMap { $0["texts"] as? [[String: String]] ?? [] }
    }

    func testGenerateFencedReplyUsesPresetsAndSanitizesImagesLinksAndKinds() throws {
        let result = try parse("""
          ```JSON
          {"blocks":[{"preset":"未知","name":"城市与建筑","elements":[
            {"kind":"heading","text":"城市展览","variant":"巨型"},
            {"kind":"interactive","text":"忽略"},
            {"kind":"image","image":"img_1","alt":"展厅"},
            {"kind":"items","display":"gallery","items":[{"title":"地图","image":"ico_1","href":"#visit"},{"title":"照片","image":"missing","href":"javascript:bad"}]},
            {"kind":"button","text":"邮件","href":"mailto:visit@example.com"},
            {"kind":"button","text":"参观","href":"HTTPS://example.com/visit"},
            {"kind":"button","text":"不支持","href":"tel:123"}
          ]}],"notes":["手写回答示例"]}
          ```
          """, prompt: .init(system: "", user: "", notes: ["来源已裁剪"]))
        let block = try XCTUnwrap(result.blocks.first)
        XCTAssertEqual(result.model, "fixture/test")
        XCTAssertEqual(block.preset, "text")
        XCTAssertEqual(block.name, "城市与建筑")
        XCTAssertEqual(block.layout.width, .narrow)
        XCTAssertEqual(block.elements.map(\.kind), [.heading, .text, .image, .items, .button, .button, .button])
        XCTAssertEqual(block.elements[0].variant, "h2")
        XCTAssertEqual(block.elements[0].text, "城市展览")
        XCTAssertEqual(block.elements[1].text, "")
        XCTAssertEqual(block.elements[3].display, .gallery)
        XCTAssertEqual(block.elements[3].items.map(\.href), ["#visit", ""])
        XCTAssertEqual(block.elements.suffix(3).map(\.href), ["mailto:visit@example.com", "HTTPS://example.com/visit", ""])
        let image = block.elements[2], items = block.elements[3]
        XCTAssertNil(image.asset)
        XCTAssertNil(items.items[0].asset)
        XCTAssertEqual(result.pendingImages, ["\(block.id)/\(image.id)": "img_1", "\(block.id)/\(items.id)/\(items.items[0].id)": "ico_1"])
        XCTAssertEqual(Array(result.notes.prefix(2)), ["来源已裁剪", "手写回答示例"])
        for reason in ["未知模板", "未知元素种类", "默认变体", "不存在的图片", "清空不符合规则的链接"] {
            XCTAssertTrue(result.notes.contains { $0.contains(reason) }, reason)
        }
        XCTAssertTrue(result.changes.isEmpty)
    }

    func testGenerateAcceptsPendingImageAsContentAndIgnoresImageWithoutSource() throws {
        let imageOnly = #"{"blocks":[{"preset":"text","elements":[{"kind":"image","image":"img_1"}]}]}"#
        XCTAssertEqual(try parse(imageOnly).pendingImages.count, 1)
        var request = fixture()
        request.source = nil
        assertError(.empty, try parse(imageOnly, request: request))
        let reply = #"{"blocks":[{"preset":"text","elements":[{"kind":"heading","text":"标题"},{"kind":"image","image":"img_1"}]}]}"#
        let result = try parse(reply, request: request)
        XCTAssertTrue(result.pendingImages.isEmpty)
        XCTAssertTrue(result.notes.contains { $0.contains("不存在的图片") })
    }

    func testRejectsWrongJSONAndEmptyGeneration() throws {
        for reply in ["不是 JSON", "[]", "null", "{}", #"{"blocks":{}}"#, #"{"blocks":[null]}"#,
                      #"{"blocks":[{"preset":"text","elements":[{"kind":"heading","text":12}]}]}"#] {
            assertError(.invalidResponse, try parse(reply))
        }
        for reply in [#"{"blocks":[]}"#, #"{"blocks":[{"preset":"text","elements":[{"kind":"heading","text":" "}]}]}"#,
                      #"{"blocks":[{"preset":"text","elements":[{"kind":"divider"}]}]}"#] {
            assertError(.empty, try parse(reply))
        }
    }

    func testRejectsOversizedRepliesRatherThanReturningAPartialResult() throws {
        let valid: [String: Any] = ["preset": "text", "elements": [["kind": "heading", "text": "城市展览"]]]
        let overflow: [[String: Any]] = [
            ["preset": "text", "elements": Array(repeating: ["kind": "text"], count: WebsiteLimits.elementsPerBlock + 1)],
            ["preset": "text", "elements": [["kind": "items", "items": Array(repeating: ["title": "条目"], count: WebsiteLimits.itemsPerElement + 1)]]],
            ["preset": "text", "elements": [["kind": "links", "items": Array(repeating: ["title": "链接"], count: WebsiteLimits.linksPerElement + 1)]]],
            ["preset": "text", "name": String(repeating: "城", count: WebsiteLimits.blockNameLength + 1), "elements": []],
            ["preset": "text", "elements": [["kind": "heading", "text": String(repeating: "城", count: WebsiteLimits.headingLength + 1)]]],
            ["preset": "text", "elements": [["kind": "button", "href": "https://example.com/" + String(repeating: "x", count: WebsiteLimits.hrefLength)]]],
            ["preset": "text", "elements": [["kind": "items", "items": [["meta": String(repeating: "城", count: WebsiteLimits.itemFieldLength + 1)]]]]],
        ]
        assertError(.invalidResponse, try parse(json(["blocks": Array(repeating: valid, count: WebsiteLimits.blocks + 1)])))
        for block in overflow { assertError(.invalidResponse, try parse(json(["blocks": [valid, block]]))) }
    }

    func testFillOnlyUpdatesScopedFieldsAndReportsExactChanges() throws {
        var request = fixture()
        let first = request.draft.blocks[0], other = request.draft.blocks[1]
        let heading = first.elements[0], group = first.elements[1], item = group.items[0]
        request.task = .fill(blocks: [first.id])
        let result = try parse("""
        {"blocks":[{"id":"\(other.id)","name":"越权"},{"id":"unknown","name":"不存在"},
          {"id":"\(first.id)","name":"展览看点","preset":"text","elements":[
            {"id":"\(other.elements[0].id)","text":"越权"},
            {"id":"\(heading.id)","text":"城市与建筑","kind":"button","variant":"primary","image":"img_1","asset":false},
            {"id":"\(group.id)","display":"list","items":[
              {"id":"unknown","title":"不新增"},
              {"id":"\(item.id)","title":"地图","text":"","meta":"参观提示","href":"javascript:bad","alt":"街道地图","image":"ico_1","asset":"不能替换"}
            ]}
          ]}
        ],"notes":["手写填写示例"]}
        """, request: request)
        var expected = request.draft.blocks
        expected[0].name = "展览看点"
        expected[0].elements[0].text = "城市与建筑"
        expected[0].elements[1].items[0] = ElementItem(id: item.id, title: "地图", text: "", meta: "参观提示", href: "",
                                                      asset: item.asset, alt: "街道地图")
        XCTAssertEqual(result.blocks, expected)
        XCTAssertEqual(Set(result.changes), [
            .init(block: first.id, field: "name", before: first.name, after: "展览看点"),
            .init(block: first.id, element: heading.id, field: "text", before: heading.text, after: "城市与建筑"),
            .init(block: first.id, element: group.id, item: item.id, field: "title", before: item.title, after: "地图"),
            .init(block: first.id, element: group.id, item: item.id, field: "text", before: item.text, after: ""),
            .init(block: first.id, element: group.id, item: item.id, field: "meta", before: item.meta, after: "参观提示"),
            .init(block: first.id, element: group.id, item: item.id, field: "href", before: item.href, after: ""),
            .init(block: first.id, element: group.id, item: item.id, field: "alt", before: item.alt, after: "街道地图")
        ])
        XCTAssertEqual(result.changes.count, 7)
        XCTAssertTrue(result.pendingImages.isEmpty)
        for reason in ["不在请求范围", "元素 id", "条目 id", "清空不符合规则的链接"] {
            XCTAssertTrue(result.notes.contains { $0.contains(reason) }, reason)
        }
    }

    func testFillNoOpAndOverflow() throws {
        var request = fixture()
        request.task = .fill(blocks: [])
        let first = request.draft.blocks[0]
        assertError(.empty, try parse(#"{"blocks":[{"id":"unknown","name":"忽略"}]}"#, request: request))
        assertError(.empty, try parse(json(["blocks": [["id": first.id, "name": first.name]]]), request: request))
        assertError(.empty, try parse(json(["blocks": [["id": first.id, "elements": [["id": first.elements[0].id,
                                  "image": "img_1", "href": "javascript:bad"]]]]]), request: request))
        let long = String(repeating: "城", count: WebsiteLimits.headingLength + 1)
        assertError(.invalidResponse, try parse(json(["blocks": [["id": first.id, "name": "改名",
                    "elements": [["id": first.elements[0].id, "text": long]]]]]), request: request))
        let result = try parse(json(["blocks": [["id": request.draft.blocks[1].id, "name": "改名"]]]), request: request)
        XCTAssertEqual(result.blocks.map(\.name), [first.name, "改名"])
    }
}
