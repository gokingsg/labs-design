import Foundation
import XCTest
@testable import LabsWebsiteCore

final class WC12SourceExtractorTests: XCTestCase {
    private let extractor = WebsiteSourceExtractor()
    private let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aH1sAAAAASUVORK5CYII="
    private let gif = "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
    private typealias JSON = [String: Any]

    func testTextRolesNormalizationDeduplicationAndLimits() throws {
        let kit = try fixture().kit
        let texts = kit.texts
        XCTAssertEqual(texts.first, .init(id: "txt_1", role: .navigation, text: "项目 首页"))
        XCTAssertEqual(texts.filter { $0.role == .heading }.map(\.level), [1, 2, 4])
        XCTAssertEqual(texts.filter { $0.role == .button }.map(\.text), ["立即开始", "查看价格"])
        XCTAssertEqual(texts.filter { $0.role == .link }.map(\.text), ["更多详情", "项目 首页"])
        XCTAssertEqual(texts.filter { $0.role == .caption }.map(\.text), ["图片说明"])
        XCTAssertEqual(texts.filter { $0.text == "项目 首页" }.count, 2, "只在同一角色内去重")
        XCTAssertEqual(texts.filter { $0.text == "一段共享文字" }.count, 1)
        XCTAssertTrue(texts.contains { $0.text == "7" })
        XCTAssertFalse(texts.contains { ["!。", "单", "移动端文字"].contains($0.text) })
        XCTAssertTrue(texts.allSatisfy { $0.href.isEmpty })
        let long = try XCTUnwrap(texts.first { $0.text.hasSuffix("…") })
        XCTAssertEqual(long.text, String(repeating: "长", count: WebsiteSourceLimits.textLength - 1) + "…")

        let many = (0..<405).map { i in
            element("p", y: Double(i * 20), h: 16, children: [text("文字 \(i)", y: Double(i * 20))])
        }
        let sections = (0..<35).map { element("section", y: Double($0 * 100), h: 90, children: $0 == 0 ? many : []) }
        let output = try extract(element("body", y: 0, h: 8100, children: sections))
        XCTAssertEqual(output.kit.texts.count, WebsiteSourceLimits.texts)
        XCTAssertEqual(output.kit.texts.last?.text, "文字 399")
        XCTAssertEqual(output.kit.sections.count, WebsiteSourceLimits.sections)
        XCTAssertEqual(output.kit.sections.last?.top, 3100)
        XCTAssertTrue(output.warnings.contains { $0.contains("上限") })
    }

    func testMultilineParagraphMergesBeforeDeduplicationAndSectionIDs() throws {
        let paragraph = "第一段 starts here and ends on the next line."
        let lines = element("p", y: 20, h: 55, children: [
            text("  on the next line.  ", x: 190, y: 56, w: 120),
            text("第一段 starts", x: 170, y: 20, w: 160),
            text("here and ends", x: 160, y: 38, w: 180, size: 16.25, weight: "410", color: paint(35, 35, 35)),
        ])
        let copy = element("p", y: 102, h: 18, children: [text(paragraph, y: 102)])
        let body = element("body", y: 0, h: 170, children: [
            element("section", y: 0, h: 80, children: [lines]),
            element("section", y: 90, h: 80, children: [copy]),
        ])
        let kit = try extract(body).kit
        XCTAssertEqual(kit.texts, [.init(id: "txt_1", role: .body, text: paragraph)])
        XCTAssertEqual(kit.sections.map(\.texts), [["txt_1"], ["txt_1"]])
    }

    func testCJKLinesJoinWithoutSpacesAndKeepSingleCharacterLine() throws {
        let paragraph = element("p", y: 0, h: 64, children: [
            text("中", y: 0, w: 16), text("文换行。", y: 20, w: 64), text("日かな한글", y: 40, w: 80),
        ])
        XCTAssertEqual(try extract(paragraph).kit.texts.map(\.text), ["中文换行。日かな한글"])
    }

    func testLatinHyphenatedLineBreaksRejoinTheWord() throws {
        let paragraph = element("p", y: 0, h: 64, children: [
            text("Inter-", y: 0), text("national docu\u{00AD}", y: 20), text("mentation", y: 40),
        ])
        XCTAssertEqual(try extract(paragraph).kit.texts.map(\.text), ["International documentation"])
    }

    func testMultilineControlsMergeNestedTextWithoutCrossingControlBoundaries() throws {
        let link = element("a", x: 100, y: 0, w: 145, h: 42, children: [
            text("English", x: 140, y: 0, w: 56, weight: "700"),
            element("small", x: 114, y: 22, w: 118, h: 15, children: [
                text("articles", x: 188, y: 22, w: 44, size: 13), text("7,275,000+", x: 114, y: 22, w: 68, size: 13),
            ]),
        ])
        let otherLink = element("a", x: 100, y: 44, w: 145, h: 18, children: [text("Deutsch", x: 140, y: 44, w: 56)])
        let button = element("button", x: 100, y: 74, w: 145, h: 42, children: [
            text("开始", x: 130, y: 74), text("采集", x: 130, y: 94),
        ])
        let kit = try extract(element("nav", y: 0, h: 120, children: [link, otherLink, button])).kit
        XCTAssertEqual(kit.texts.map(\.text), ["English 7,275,000+ articles", "Deutsch", "开始采集"])
        XCTAssertEqual(kit.texts.map(\.role), [.navigation, .navigation, .button])
        XCTAssertEqual(kit.sections.first?.links, ["txt_1", "txt_2"])
        XCTAssertEqual(kit.sections.first?.buttons, ["txt_3"])
    }

    func testDifferentFontSizesWeightsColorsAndLargeGapsStaySeparate() throws {
        let lines = element("div", y: 0, h: 155, children: [
            text("默认字号", y: 0), text("不同字号", y: 22, size: 20),
            text("不同字重", y: 44, size: 20, weight: "700"),
            text("不同颜色", y: 66, size: 20, weight: "700", color: paint(204, 54, 0)),
            text("间距较大", y: 130, size: 20, weight: "700", color: paint(204, 54, 0)),
        ])
        XCTAssertEqual(try extract(lines).kit.texts.map(\.text), ["默认字号", "不同字号", "不同字重", "不同颜色", "间距较大"])
    }

    func testSideBySideColumnsStaySeparate() throws {
        let columns = element("div", y: 0, h: 80, children: [
            text("右栏第一行", x: 410, y: 0), text("左栏第一行", x: 100, y: 0),
            text("左栏第二行", x: 100, y: 20), text("右栏第二行", x: 410, y: 20),
        ])
        XCTAssertEqual(try extract(columns).kit.texts.map(\.text), ["左栏第一行", "右栏第一行", "左栏第二行", "右栏第二行"])
    }

    func testTextDoesNotCrossParentOrInterveningElement() throws {
        let first = element("p", x: 100, y: 0, h: 16, children: [text("上一段", y: 0)])
        let separator = element("span", x: 100, y: 38, h: 2)
        let second = element("p", x: 100, y: 20, h: 45, children: [text("下一段", y: 20), separator, text("另起一段", y: 42)])
        let body = element("body", y: 0, h: 80, children: [first, second])
        XCTAssertEqual(try extract(body).kit.texts.map(\.text), ["上一段", "下一段", "另起一段"])
    }

    func testMergedParagraphIsTruncatedOnce() throws {
        let half = String(repeating: "长", count: WebsiteSourceLimits.textLength / 2 + 5)
        let body = element("p", y: 0, h: 40, children: [text(half, y: 0), text(half, y: 20)])
        let kit = try extract(body).kit
        XCTAssertEqual(kit.texts.map(\.text), [String(repeating: "长", count: WebsiteSourceLimits.textLength - 1) + "…"])
        XCTAssertEqual(kit.sections.first?.texts, ["txt_1"])
    }

    func testMediaPCAssetsOnlyHashDimensionsAndWarnings() throws {
        let output = try fixture()
        XCTAssertEqual(output.title, "网站来源测试")
        XCTAssertEqual(output.kit.images.count, 2)
        let hero = try XCTUnwrap(output.kit.images.first)
        XCTAssertEqual(hero.file, "images/6528ab9015aa9548.png")
        XCTAssertEqual(hero.alt, "首屏照片")
        XCTAssertEqual(hero.width, 520)
        XCTAssertEqual(hero.height, 300)
        XCTAssertEqual(hero.bytes, Data(base64Encoded: png)?.count)
        XCTAssertEqual(output.files[hero.file], Data(base64Encoded: png))
        XCTAssertEqual(output.kit.images.last?.mime, "image/webp")
        XCTAssertEqual(output.kit.images.last?.width, 1440)
        XCTAssertEqual(output.kit.icons.count, 2)
        let svg = try XCTUnwrap(output.kit.icons.first { $0.mime == "image/svg+xml" })
        XCTAssertEqual(svg.label, "brand-mark")
        XCTAssertEqual(svg.width, 20)
        XCTAssertEqual(svg.height, 24)
        XCTAssertEqual(output.files[svg.file], Data(#"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg>"#.utf8))
        let icon = try XCTUnwrap(output.kit.icons.first { $0.mime == "image/gif" })
        XCTAssertEqual(icon.width, 96)
        XCTAssertEqual(icon.height, 96)
        XCTAssertEqual(icon.label, "小图标")
        XCTAssertEqual(output.files.count, 4)
        XCTAssertTrue(output.warnings.contains("有 1 张图片没有数据，已跳过。"))
        XCTAssertTrue(output.warnings.contains("有 1 张图片的格式不受支持，已跳过。"))
    }

    func testPaletteAndVisualSections() throws {
        let kit = try fixture().kit
        XCTAssertEqual(kit.colors.first { $0.role == .background }?.hex, "#FAFAFA")
        XCTAssertEqual(kit.colors.first { $0.role == .surface }?.hex, "#EEEEEE")
        XCTAssertEqual(kit.colors.first { $0.role == .text }?.hex, "#222222")
        XCTAssertEqual(kit.colors.filter { $0.role == .border }.map(\.hex), ["#CCCCCC"])
        XCTAssertEqual(kit.colors.filter { $0.role == .accent }.map(\.hex), ["#2667E0", "#CC3600"])
        XCTAssertFalse(kit.colors.contains { ["#2869E1", "#FF00FF"].contains($0.hex) })
        for role in SourceColor.Role.allCases {
            XCTAssertEqual(kit.colors.filter { $0.role == role }.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-10)
        }

        XCTAssertEqual(kit.sections.map(\.tag), ["header", "section", "section", "footer"])
        XCTAssertEqual(kit.sections.map(\.hint), [.navigation, .hero, .content, .footer])
        XCTAssertEqual(kit.sections.map(\.top), [0, 80, 590, 970])
        XCTAssertEqual(kit.sections.map(\.index), [0, 1, 2, 3])
        let hero = kit.sections[1], cards = kit.sections[2]
        XCTAssertEqual(kit.sections.first?.links, ["txt_1"])
        XCTAssertEqual(kit.sections.first?.icons, ["ico_1"])
        XCTAssertEqual(hero.align, "leading")
        XCTAssertEqual(hero.mediaSide, "end")
        XCTAssertEqual(hero.background, "#EEEEEE")
        XCTAssertEqual(hero.headings.compactMap(kit.text).map(\.text), ["网页标题"])
        XCTAssertEqual(cards.repeats, [3])
        XCTAssertEqual(cards.images, ["img_2", "img_1"], "重复图片复用首次出现的 id")
        XCTAssertEqual(cards.texts.compactMap(kit.text).prefix(3).map(\.text), ["卡片 1", "卡片 2", "卡片 3"])
        XCTAssertEqual(hero.texts.first, kit.sections.last?.texts.first, "不同分段可引用同一文案")
    }

    func testEmptyInvalidAndSHA256Vectors() throws {
        XCTAssertThrowsError(try extractor.extract(figmaImport: Data(#"{"format":"labs-figma-capture/1","views":{"mobile":{}}}"#.utf8)))
        XCTAssertThrowsError(try extractor.extract(figmaImport: Data(#"{"format":"other","views":{"pc":{"dom":{}}}}"#.utf8)))
        XCTAssertTrue(try extract(element("body", y: 0, h: 0)).warnings.contains { $0.contains("页面文字很少") })
        XCTAssertEqual(try WebsiteSourceDigest.sha256(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(try WebsiteSourceDigest.sha256(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    private func fixture() throws -> WebsiteSourceExtraction {
        let blue = paint(38, 103, 224), nearBlue = paint(40, 105, 225), red = paint(204, 54, 0)
        let line = paint(204, 204, 204)
        let svg = #"<svg><path d="M0 0"/></svg>"#
        let nav = element("header", y: 0, h: 66, children: [
            ["type": "svg", "name": "svg#brand-mark", "svg": svg, "rect": rect(16, 12, 20, 24)],
            element("nav", x: 150, y: 8, w: 300, h: 40, children: [
                element("a", x: 160, y: 8, w: 120, h: 36, children: [text("  项目 \n  首页  ", x: 170, y: 16)]),
                element("a", x: 280, y: 8, w: 120, h: 36, children: [text("项目 首页", x: 290, y: 16)]),
            ]),
        ])
        let hero = element("section", y: 80, h: 500, styles: ["background": paint(238, 238, 238)], children: [
            element("h1", x: 100, y: 105, w: 350, h: 48, children: [text("网页标题", x: 105, y: 110, size: 44)]),
            text("一段共享文字", x: 105, y: 176),
            element("button", x: 100, y: 210, w: 160, h: 48, styles: ["background": blue], children: [text("立即开始", x: 108, y: 220)]),
            element("a", x: 100, y: 268, w: 160, h: 48, styles: ["background": nearBlue], children: [text("查看价格", x: 108, y: 276, w: 95)]),
            element("a", x: 100, y: 333, w: 160, h: 30, children: [text("更多详情", x: 108, y: 338, color: red)]),
            element("a", x: 100, y: 370, w: 160, h: 22, children: [text("项目 首页", x: 108, y: 375)]),
            text("图片说明", x: 105, y: 411, size: 12),
            image("hero.png", name: "img 首屏照片", x: 720, y: 106, w: 520, h: 300),
            image("small.gif", name: "img 小图标", x: 40, y: 451, w: 96, h: 96),
        ])
        let cards = (1...3).map { i in
            let x = Double(100 + (i - 1) * 338)
            return element("article", x: x, y: 680, w: 300, h: 96,
                           styles: ["background": paint(236, 238, 238), "borders": ["top": ["w": 1, "color": line]]],
                           children: [text("卡片 \(i)", x: x + 5, y: 700)])
        }
        let features = element("section", y: 590, h: 360,
            styles: ["bgSnapshot": [["file": "/web-assets/background.webp", "w": 1440, "h": 360]], "background": paint(255, 0, 255, 0.49)],
            children: cards + [text("无标签大标题", x: 490, y: 611, size: 32, weight: "700"),
            element("h4", x: 100, y: 790, w: 150, h: 22, children: [text("四级标题", x: 105, y: 790)]),
            text("7", x: 100, y: 822), text("!。", x: 200, y: 822), text("单", x: 300, y: 822),
            text(String(repeating: "长", count: 605), x: 100, y: 850),
            image("alias.png", name: "img 别名", x: 650, y: 810, w: 120, h: 125),
            image(nil, name: "img", x: 800, y: 815, w: 130, h: 130),
            image("unsupported.avif", name: "img", x: 960, y: 815, w: 130, h: 130),
            image("small.gif", name: "img 长条", x: 1100, y: 815, w: 97, h: 96)])
        let footer = element("footer", y: 970, h: 105, children: [text("一段共享文字", x: 590, y: 995),
            ["type": "svg", "name": "svg", "svg": svg, "rect": rect(61, 975, 20, 24)]])
        let wrapper = element("div", y: 0, h: 1075, children: [footer, nav,
            element("main", y: 80, h: 875, children: [features, element("div", y: 580, h: 10), hero])])
        let body = element("body", y: 0, h: 1075, styles: ["background": paint(250, 250, 250)], children: [wrapper])
        return try extract(body, assets: [
            "hero.png": ["mime": "image/png", "data": png], "alias.png": ["mime": "image/png", "data": png],
            "small.gif": ["mime": "image/gif", "data": gif],
            "background.webp": ["mime": "image/webp", "data": Data([82,73,70,70,0,0,0,0,87,69,66,80]).base64EncodedString()],
            "unsupported.avif": ["mime": "image/avif", "data": gif],
        ])
    }

    private func extract(_ root: JSON, assets: [String: JSON] = [:]) throws -> WebsiteSourceExtraction {
        let input: JSON = ["format": "labs-figma-capture/1", "title": "网站来源测试", "views": [
            "pc": ["dom": ["root": root], "assets": assets], "mobile": ["dom": ["root": text("移动端文字", y: 0)], "assets": true],
        ]]
        return try extractor.extract(figmaImport: JSONSerialization.data(withJSONObject: input))
    }
    private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> JSON { ["x": x, "y": y, "w": w, "h": h] }
    private func paint(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> JSON { ["r": r, "g": g, "b": b, "a": a] }
    private func text(_ text: String, x: Double = 100, y: Double, w: Double = 130, size: Double = 16,
                      weight: String = "400", color: JSON? = nil) -> JSON {
        ["type": "text", "text": text, "rect": rect(x, y, w, size),
         "styles": ["fontSize": size, "fontWeight": weight, "color": color ?? paint(34, 34, 34)]]
    }
    private func element(_ tag: String, x: Double = 0, y: Double, w: Double = 1440, h: Double,
                         styles: JSON = [:], children: [JSON] = []) -> JSON {
        ["type": "element", "tag": tag, "rect": rect(x, y, w, h), "styles": styles, "children": children]
    }
    private func image(_ file: String?, name: String, x: Double, y: Double, w: Double, h: Double) -> JSON {
        var node: JSON = ["type": "image", "name": name, "rect": rect(x, y, w, h)]
        if let file { node["src"] = "/web-assets/" + file }
        return node
    }
}
