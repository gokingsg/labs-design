import XCTest
@testable import LabsWebsiteCore

final class WC01ValidationTests: XCTestCase {
    private let asset = "asset:project/ast_0123456789abcdef"
    private let foreign = "asset:other/ast_0123456789abcdef"

    private struct ContentCase {
        let name: String
        let elements: [BlockElement]
        let expected: [String]
        var preset = "text"
        var layout = BlockLayout()
        var available: Set<String> = []
        var blockName = "区块"
    }

    func testContentRules() {
        func element(_ kind: ElementKind, _ text: String = "", href: String = "", asset: String? = nil, alt: String = "",
                     items: [ElementItem] = []) -> BlockElement {
            BlockElement(id: "el_00000001", kind: kind, variant: kind.variants.first ?? "", text: text, href: href,
                         asset: asset, alt: alt, items: items)
        }
        let blankBlock = "error:-:-:-:区块没有任何有内容的元素"
        let imageMissing = "error:el_00000001:-:asset:图片不在当前项目素材中，请重新选择"
        let imageAlt = "warning:el_00000001:-:alt:图片缺少替代文字"
        let emptyItems = "error:el_00000001:-:items:条目组没有填写内容"
        let split = BlockLayout(arrangement: .split)
        let splitWarning = "warning:-:-:layout:左右排列的区块没有图片"
        let navWarning = "warning:-:-:href:导航没有链接"
        let format = "链接格式不正确：仅支持 http、https、mailto、tel 或 # 开头的页内锚点"
        let body = element(.text, "活动说明")
        let itemID = "itm_00000002"
        let cases: [ContentCase] = [
            .init(name: "空区块", elements: [], expected: [blankBlock]),
            .init(name: "仅分隔线", elements: [element(.divider)], expected: [blankBlock]),
            .init(name: "正文空白", elements: [element(.text, " \t\n　")], expected: [blankBlock]),
            .init(name: "正文完整", elements: [body], expected: []),
            .init(name: "眉题可作为内容", elements: [element(.eyebrow, "开放日")], expected: []),
            .init(name: "标题空白", elements: [element(.heading, "　")], expected: [blankBlock, "error:el_00000001:-:text:标题不能为空"]),
            .init(name: "标题完整", elements: [element(.heading, "开放日")], expected: []),
            .init(name: "按钮全空", elements: [element(.button)], expected: [blankBlock]),
            .init(name: "按钮只有文字", elements: [element(.button, "报名")], expected: [blankBlock, "error:el_00000001:-:href:按钮缺少链接"]),
            .init(name: "按钮只有链接", elements: [element(.button, "　", href: "#报名")], expected: [blankBlock, "error:el_00000001:-:text:按钮缺少文字"]),
            .init(name: "按钮链接含空格", elements: [element(.button, "报名", href: " ")], expected: ["error:el_00000001:-:href:\(format)"]),
            .init(name: "按钮齐备", elements: [element(.button, "报名", href: "#报名")], expected: []),
            .init(name: "图片占位无警告", elements: [element(.image)], expected: [blankBlock]),
            .init(name: "只有替代文字", elements: [element(.image, alt: "开放日")], expected: [blankBlock]),
            .init(name: "项目外图片", elements: [element(.image, asset: foreign, alt: "主视觉")], expected: [imageMissing], available: [asset]),
            .init(name: "不信任格式错误的引用", elements: [element(.image, asset: "asset:library/x", alt: "主视觉")], expected: [imageMissing], available: ["asset:library/x"]),
            .init(name: "项目图片缺替代文字", elements: [element(.image, asset: asset, alt: "　")], expected: [imageAlt], available: [asset]),
            .init(name: "项目图片完整", elements: [element(.image, asset: asset, alt: "主视觉")], expected: [], available: [asset]),
            .init(name: "空条目组", elements: [element(.items)], expected: [blankBlock, emptyItems]),
            .init(name: "有条目但全空", elements: [element(.items, items: [ElementItem(id: itemID, title: "　")])], expected: [blankBlock, emptyItems]),
            .init(name: "带附注的条目", elements: [element(.items, items: [ElementItem(id: itemID, meta: "48")])], expected: []),
            .init(name: "条目图片缺替代文字", elements: [element(.items, items: [ElementItem(id: itemID, asset: asset)])],
                  expected: ["warning:el_00000001:\(itemID):alt:图片缺少替代文字"], available: [asset]),
            .init(name: "条目图片不在项目中", elements: [element(.items, items: [ElementItem(id: itemID, asset: foreign, alt: "产品")])],
                  expected: ["error:el_00000001:\(itemID):asset:图片不在当前项目素材中，请重新选择"], available: [asset]),
            .init(name: "条目链接非法", elements: [element(.items, items: [ElementItem(id: itemID, title: "相关信息", href: "data:text/plain,x")])],
                  expected: ["error:el_00000001:\(itemID):href:\(format)"]),
            .init(name: "空链接占位", elements: [element(.links, items: [ElementItem(id: itemID)])], expected: [blankBlock]),
            .init(name: "图文排列只有正文", elements: [body], expected: [splitWarning], layout: split),
            .init(name: "图文排列有图", elements: [element(.image, asset: asset, alt: "主视觉")], expected: [], layout: split, available: [asset]),
            .init(name: "图文排列有条目图", elements: [element(.items, items: [ElementItem(id: itemID, asset: asset, alt: "产品")])], expected: [], layout: split, available: [asset]),
            .init(name: "导航只有品牌", elements: [body], expected: [navWarning], preset: "nav"),
            .init(name: "导航有链接", elements: [element(.links, items: [ElementItem(id: itemID, title: "首页", href: "#首页")])], expected: [], preset: "nav"),
            .init(name: "导航没有可用链接", elements: [element(.links, items: [ElementItem(id: itemID, title: "首页", href: "/index")])],
                  expected: [navWarning, "error:el_00000001:\(itemID):href:\(format)"], preset: "nav"),
            .init(name: "区块名超长", elements: [body], expected: ["error:-:-:name:区块名称不能超过 60 字"], blockName: String(repeating: "字", count: 61)),
            .init(name: "标题超长", elements: [element(.heading, String(repeating: "字", count: 121))], expected: ["error:el_00000001:-:text:标题不能超过 120 字"]),
            .init(name: "正文刚好", elements: [element(.text, String(repeating: "字", count: 2000))], expected: []),
            .init(name: "正文超长", elements: [element(.text, String(repeating: "字", count: 2001))], expected: ["error:el_00000001:-:text:正文不能超过 2000 字"]),
            .init(name: "按钮文字超长", elements: [element(.button, String(repeating: "字", count: 25), href: "#x")], expected: ["error:el_00000001:-:text:按钮文字不能超过 24 字"]),
            .init(name: "按钮链接超长", elements: [element(.button, "报名", href: "#" + String(repeating: "a", count: 2048))],
                  expected: ["error:el_00000001:-:href:链接不能超过 2048 字"]),
            .init(name: "替代文字超长", elements: [element(.image, asset: asset, alt: String(repeating: "字", count: 401))],
                  expected: ["error:el_00000001:-:alt:替代文字不能超过 400 字"], available: [asset]),
            .init(name: "链接文字超长", elements: [element(.links, items: [ElementItem(id: itemID, title: String(repeating: "字", count: 25), href: "#x")])],
                  expected: ["error:el_00000001:\(itemID):title:链接文字不能超过 24 字"]),
        ]
        XCTAssertGreaterThanOrEqual(cases.count, 30)
        for row in cases {
            let block = WebsiteBlock(id: "blk_00000001", preset: row.preset, name: row.blockName, layout: row.layout, elements: row.elements)
            let issues = WebsiteValidation.issues(WebsiteDraft(blocks: [block]), availableAssets: row.available)
            XCTAssertTrue(issues.allSatisfy { $0.block == block.id }, row.name)
            XCTAssertEqual(issues.map { "\($0.severity.rawValue):\($0.element ?? "-"):\($0.item ?? "-"):\($0.field ?? "-"):\($0.message)" }, row.expected, row.name)
        }
    }

    func testIssueOrderAndAllItemLengthFields() {
        let long = String(repeating: "字", count: 401)
        let group = BlockElement(id: "el_00000002", kind: .items, display: .list, items: [
            ElementItem(id: "itm_00000003", title: long, text: long, meta: long, href: "#" + String(repeating: "a", count: 2048), alt: long),
            ElementItem(id: "itm_00000004", title: "说明", href: "//example.com"),
        ])
        let first = WebsiteBlock(id: "blk_00000005", preset: "list", name: "列表", layout: .init(), elements: [
            BlockElement(id: "el_00000006", kind: .heading, variant: "h2"), group,
        ])
        let second = WebsiteBlock(id: "blk_00000001", preset: "split", name: "图片", layout: .init(arrangement: .split), elements: [])
        let issues = WebsiteValidation.issues(.init(blocks: [first, second]), availableAssets: [])
        XCTAssertEqual(issues.map(\.block), Array(repeating: first.id, count: 7) + [second.id, second.id])
        XCTAssertEqual(issues.map(\.element), ["el_00000006"] + Array(repeating: group.id, count: 6) + [nil, nil])
        XCTAssertEqual(issues.map(\.item), [nil] + Array(repeating: "itm_00000003", count: 5) + ["itm_00000004", nil, nil])
        XCTAssertEqual(issues.map(\.field), ["text", "title", "text", "meta", "href", "alt", "href", nil, "layout"])
        XCTAssertEqual(issues.blocking.count, 8)
        XCTAssertEqual(Set(issues.map(\.id)).count, issues.count)
    }

    func testHrefAllowlistAndBoundaries() {
        let maxAnchor = "#" + String(repeating: "字", count: WebsiteLimits.hrefLength - 1)
        let valid = ["http://example.com", "HTTP://EXAMPLE.COM", "hTtPs://example.com:443/a?b=1#c",
                     "https://例子.测试/页面", "https://localhost", "https://127.0.0.1:8080/", "https://[::1]/",
                     "https://[2001:db8:0:0:0:0:0:1]/", "https://[::ffff:192.0.2.1]/",
                     "https://example.com./", "https://example.com/a%20b", "mailto:hi@example.com?subject=hello",
                     "MAILTO:hi@example.com", "tel:+86-1234", "TEL:1234", "#内容", maxAnchor]
        let invalid = ["", "javascript:alert(1)", "JaVaScRiPt:foo", "data:text/html,x", "file:///a", "ftp://example.com",
                       "http:", "https:example.com", "https:/example.com", "https://", "https:///example.com", "https://?q=x",
                       "https://[::::]/", "https://[bad:host]/", "https://[::ffff:192.0.2.256]/", "https://foo%3Abar/",
                       "https://.", "https://example..com", "https://-example.com", "https://example.com:bad", "//example.com",
                       "/a", "a.html", "#", "#a b", "#a\n", "#a　b", "mailto:", "tel:", "mailto://example.com", "tel:#",
                       " HTTP://example.com", "https://example.com/ ", "ht\ntp://example.com", "https://a\\b", maxAnchor + "字"]
        for href in valid { XCTAssertTrue(WebsiteValidation.isValidHref(href), href.debugDescription) }
        for href in invalid { XCTAssertFalse(WebsiteValidation.isValidHref(href), href.debugDescription) }
    }
}
