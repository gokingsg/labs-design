import XCTest
import LabsWebsiteCore
import LabsWebsiteRender

final class WC02SiteBuilderTests: XCTestCase {
    private func build(_ elements: [BlockElement], name: String = "渲染测试",
                       resolve: (String) -> SiteAssetSource? = { _ in nil }) throws -> SiteFiles {
        let block = WebsiteBlock(id: "blk_00000001", preset: "text", name: "测试区块", layout: .init(), elements: elements)
        return SiteBuilder.files(draft: WebsiteDraft(blocks: [block]), style: try XCTUnwrap(SiteStyles.style("editorial")),
                                 projectName: name, resolveAsset: resolve)
    }

    func testEscapesTextAndAttributesIndependently() throws {
        let input = "<>&\"'</script>"
        let html = try build([
            .init(id: "h", kind: .heading, variant: "h1", text: input),
            .init(id: "p", kind: .text, text: input),
            .init(id: "b", kind: .button, text: input, href: "https://example.invalid/?q=\(input)"),
            .init(id: "i", kind: .image, asset: WC02Fixture.asset(0), alt: input),
        ], name: input, resolve: { WC02Fixture.resolve($0) }).html
        let text = "&lt;&gt;&amp;\"'&lt;/script&gt;"
        let value = "&lt;&gt;&amp;&quot;&#39;&lt;/script&gt;"
        XCTAssertTrue(html.contains("<title>\(text)</title>"))
        XCTAssertTrue(html.contains("<h1>\(text)</h1>"))
        XCTAssertTrue(html.contains("<p class=\"text--body\">\(text)</p>"))
        XCTAssertTrue(html.contains("href=\"https://example.invalid/?q=\(value)\">\(text)</a>"))
        XCTAssertTrue(html.contains("alt=\"\(value)\" loading=\"lazy\" width=\"320\" height=\"180\">"))
        XCTAssertFalse(html.lowercased().contains("</script>"))
        XCTAssertFalse(html.lowercased().contains("<script"))
    }

    func testFifteenShapesWithTwoStylesAndStableOutput() throws {
        let draft = WC02Fixture.draft()
        let presets = ["nav", "hero-center", "hero-split", "split", "text", "cards", "list", "gallery", "metrics", "steps",
                       "logos", "quote", "faq", "cta", "footer"]
        let expectedClasses = [
            "bar leading end regular compact plain 3", "stack center end regular spacious inverse 3", "split leading end wide regular plain 3",
            "split trailing start regular regular muted 3", "stack leading end narrow regular plain 3", "stack leading end regular regular muted 3",
            "stack leading end narrow regular plain 3", "stack leading end full regular muted 3", "stack center end regular regular plain 4",
            "stack leading end regular regular muted 4", "stack center end regular regular plain 6", "stack center end narrow regular muted 3",
            "stack leading end narrow regular plain 3", "stack center end regular spacious accent 3", "bar leading end regular compact inverse 3",
        ]
        var baseline: String?
        for id in ["editorial", "ant-design-web"] {
            let style = try XCTUnwrap(SiteStyles.style(id))
            func generate() -> SiteFiles {
                SiteBuilder.files(draft: draft, style: style, projectName: "纸与光", resolveAsset: { WC02Fixture.resolve($0) })
            }
            let result = generate()
            XCTAssertEqual(result, generate())
            if let baseline { XCTAssertEqual(result.html, baseline) } else { baseline = result.html }
            XCTAssertTrue(result.html.hasPrefix("<!doctype html>\n<html lang=\"zh-CN\">"))
            XCTAssertTrue(result.html.contains("<meta charset=\"utf-8\">"))
            XCTAssertTrue(result.html.contains("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"))
            XCTAssertTrue(result.html.contains("<link rel=\"stylesheet\" href=\"css/site.css\">"))
            XCTAssertEqual(count("<section ", result.html), 15)
            for index in presets.indices {
                let blockID = WC02Fixture.blockID(index + 1)
                let classes = zip(["layout", "align", "media", "width", "spacing", "surface", "columns"],
                                  expectedClasses[index].split(separator: " ")).map { "\($0)--\($1)" }.joined(separator: " ")
                XCTAssertTrue(result.html.contains("<section data-block=\"\(blockID)\" data-preset=\"\(presets[index])\" class=\"block \(classes)\""))
            }
            for display in ItemsDisplay.allCases {
                XCTAssertEqual(count("class=\"items items--\(display.rawValue)\"", result.html), 1)
            }
            XCTAssertEqual(count("<h1>", result.html), 2)
            XCTAssertTrue(result.html.contains("<h2>关于展览</h2>"))
            XCTAssertTrue(result.html.contains("<h3>纸与光</h3>"))
            for variant in ElementKind.button.variants { XCTAssertTrue(result.html.contains("class=\"button button--\(variant)\"")) }
            XCTAssertEqual(count("<div class=\"buttons\">", result.html), 4)
            XCTAssertEqual(count("<nav class=\"links\">", result.html), 2)
            XCTAssertEqual(count("<details>", result.html), 2)
            XCTAssertTrue(result.html.contains("<summary>需要预约吗？</summary>"))
            XCTAssertTrue(result.html.contains("<blockquote class=\"text--quote\">"))
            XCTAssertTrue(result.html.contains("<ol class=\"items items--steps\">"))
            XCTAssertTrue(result.html.contains("<hr>"))
            XCTAssertEqual(count("class=\"block__media\"", result.html), 2)
            XCTAssertEqual(count("class=\"block__copy\"", result.html), 2)
            XCTAssertEqual(result.assets.map(\.path), WC02Fixture.imageIDs.map { "assets/\($0).png" })
            for path in result.assets.map(\.path) { XCTAssertTrue(result.html.contains("src=\"\(path)\"")) }
            XCTAssertTrue(result.notes.isEmpty)
            XCTAssertFalse(result.html.contains("<script"))
            XCTAssertFalse(result.html.contains("data-placeholder"))
            XCTAssertFalse(result.html.contains("://"))
        }
    }

    func testEmptyElementsAndItemsAndMissingAssets() throws {
        let missing = "asset:示例项目/ast_0000000000000010"
        let elements: [BlockElement] = [
            .init(id: "h", kind: .heading, text: " \t\n"), .init(id: "p", kind: .text), .init(id: "e", kind: .eyebrow),
            .init(id: "b", kind: .button, text: "没有链接"), .init(id: "u", kind: .button, href: "#a"),
            .init(id: "i", kind: .image, alt: "没有引用"), .init(id: "m", kind: .image, asset: missing, alt: "不在项目里"),
            .init(id: "l", kind: .links, items: [.init(id: "l1", href: "#a"), .init(id: "l2", title: "没有地址")]),
            .init(id: "c", kind: .items, items: [.init(id: "blank", text: "  "), .init(id: "missing", asset: missing)]),
        ]
        let result = try build(elements)
        XCTAssertTrue(result.html.contains("id=\"blk_00000001\"></section>"))
        XCTAssertFalse(result.html.contains("class=\"block__inner\""))
        XCTAssertTrue(result.assets.isEmpty)
        XCTAssertEqual(result.notes, ["图片「不在项目里」无法读取，已跳过", "图片「ast_0000000000000010」无法读取，已跳过"])

        let faq = BlockElement(id: "faq", kind: .items, display: .faq, items: [
            .init(id: "empty"), .init(id: "title", title: "有效问题"), .init(id: "lost", asset: missing),
        ])
        let mixed = try build([faq])
        XCTAssertEqual(count("<details>", mixed.html), 1)
        XCTAssertEqual(count("<img ", mixed.html), 0)
    }

    func testAssetsResolvePerOccurrenceAndDeduplicateInDraftOrder() throws {
        let draft = WebsiteDraft(blocks: [
            .init(id: "blk_00000001", preset: "split", name: "素材次序", layout: .init(arrangement: .split), elements: [
                .init(id: "items", kind: .items, items: [.init(id: "a", asset: WC02Fixture.asset(1), alt: "第一张")]),
                .init(id: "image", kind: .image, asset: WC02Fixture.asset(0), alt: "第二张"),
                .init(id: "same", kind: .image, asset: WC02Fixture.asset(1), alt: "重复引用"),
            ]),
        ])
        var calls: [String] = []
        let result = SiteBuilder.files(draft: draft, style: try XCTUnwrap(SiteStyles.style("editorial")), projectName: "素材") { ref in
            calls.append(ref)
            var source = WC02Fixture.resolve(ref)
            source?.width = nil
            return source
        }
        XCTAssertEqual(calls, [WC02Fixture.asset(1), WC02Fixture.asset(0), WC02Fixture.asset(1)])
        XCTAssertEqual(result.assets.map(\.source.reference), [WC02Fixture.asset(1), WC02Fixture.asset(0)])
        XCTAssertEqual(count("<img ", result.html), 3)
        XCTAssertEqual(count(" height=\"180\"", result.html), 3)
        XCTAssertFalse(result.html.contains(" width=\""))
        XCTAssertTrue(result.notes.isEmpty)
    }

    func testUnsafePathsAndSchemesDoNotReachHTML() throws {
        let elements = ["javascript:无效", "data:无效", "//example.invalid", "https://", "ht\ttps://example.invalid",
                        "#blk_00000001", "mailto:paper@example.invalid", "tel:+123456789"].enumerated().map { index, href in
            BlockElement(id: "b\(index)", kind: .button, variant: "<script>", text: "链接\(index)", href: href)
        }
        let image = BlockElement(id: "i", kind: .image, asset: WC02Fixture.asset(0))
        let result = try build(elements + [image]) { ref in
            SiteAssetSource(reference: ref, assetID: "../外部", fileURL: URL(fileURLWithPath: "/不可用"), fileExtension: "png")
        }
        XCTAssertEqual(count("class=\"button button--primary\"", result.html), 3)
        XCTAssertEqual(count("class=\"buttons\"", result.html), 1)
        XCTAssertFalse(result.html.contains("script"))
        XCTAssertFalse(result.html.contains("<img"))
        XCTAssertTrue(result.assets.isEmpty)
        XCTAssertEqual(result.notes.count, 1)
    }

    func testAllStyleVariablesAndScaling() throws {
        let keys = "ink subtle line paper surface muted inverse on-inverse accent on-accent font-body font-title h1 h2 h3 h1-mobile h2-mobile body body-weight title-weight leading space radius button-radius"
        let expected = Set(keys.split(separator: " ").map { "--" + $0 })
        XCTAssertEqual(SiteStyles.all.count, 53)
        for style in SiteStyles.all {
            let css = SiteBuilder.files(draft: WebsiteDraft(), style: style, projectName: "风格") { _ in nil }.css
            let lines = css.prefix(while: { $0 != "}" }).split(separator: "\n").dropFirst()
            var names: Set<String> = []
            for line in lines {
                let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                XCTAssertEqual(parts.count, 2, style.id)
                guard parts.count == 2 else { continue }
                XCTAssertTrue(names.insert(parts[0]).inserted, style.id)
                XCTAssertTrue(parts[1].hasSuffix(";") && parts[1].count > 1, style.id)
                XCTAssertFalse(parts[1].lowercased().contains("nan"), style.id)
            }
            XCTAssertEqual(names, expected, style.id)
            XCTAssertTrue(css.contains(#"-apple-system, "PingFang SC", "Helvetica Neue", sans-serif"#))
            XCTAssertFalse(css.contains("@import"))
            XCTAssertFalse(css.contains("url("))
            if style.id == "ant-design-web" {
                for declaration in ["--accent: #1677FF;", "--h1: 48.00px;", "--h2: 30.00px;", "--body: 16.00px;",
                                    "--radius: 6.00px;", "--button-radius: 6.00px;", "--font-title: \"Noto Sans SC\","] {
                    XCTAssertTrue(css.contains(declaration), declaration)
                }
            }
        }
    }

    func testOptionalOfflineSample() throws {
        guard let destination = ProcessInfo.processInfo.environment["LABS_WC02_SAMPLE"], !destination.isEmpty else {
            throw XCTSkip("未指定离线样例写入目录（LABS_WC02_SAMPLE）")
        }
        let folder = URL(fileURLWithPath: destination, isDirectory: true)
        let assets = folder.appendingPathComponent("assets", isDirectory: true)
        let css = folder.appendingPathComponent(SiteFiles.cssPath)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: css.deletingLastPathComponent(), withIntermediateDirectories: true)
        let files = SiteBuilder.files(draft: WC02Fixture.draft(), style: try XCTUnwrap(SiteStyles.style("editorial")),
                                      projectName: "纸与光 · 离线测试示例", resolveAsset: { WC02Fixture.resolve($0, folder: assets) })
        for asset in files.assets {
            let index = try XCTUnwrap(WC02Fixture.imageIDs.firstIndex(of: asset.source.assetID))
            XCTAssertTrue(WC02Fixture.makePNG(asset.source.fileURL, index: index))
        }
        try files.html.write(to: folder.appendingPathComponent(SiteFiles.htmlPath), atomically: true, encoding: .utf8)
        try files.css.write(to: css, atomically: true, encoding: .utf8)
        XCTAssertTrue(files.notes.isEmpty)
    }

    private func count(_ needle: String, _ html: String) -> Int {
        html.components(separatedBy: needle).count - 1
    }
}
