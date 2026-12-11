import Foundation
import LabsWebsiteCore
import XCTest

final class WC13InferenceTests: XCTestCase {
    private func infer(_ kit: WebsiteSourceKit, file: StaticString = #filePath, line: UInt = #line) throws -> WebsiteInference {
        var ids = WebsiteIDGenerator.sequential()
        let result = WebsiteWireframeInferrer().infer(kit, ids: &ids)
        var draft = WebsiteDraft()
        _ = try WebsiteEditor.apply(.replaceBlocks(result.blocks), to: &draft, ids: &ids)
        XCTAssertEqual(result.blocks, draft.blocks, file: file, line: line)
        var positions: Set<String> = []
        for block in draft.blocks {
            XCTAssertEqual(block.name, BlockPresets.preset(block.preset)?.name, file: file, line: line)
            for element in block.elements {
                XCTAssertNil(element.asset, file: file, line: line)
                if element.kind == .image { positions.insert("\(block.id)/\(element.id)") }
                for item in element.items {
                    XCTAssertNil(item.asset, file: file, line: line)
                    if element.kind == .items { positions.insert("\(block.id)/\(element.id)/\(item.id)") }
                }
            }
        }
        XCTAssertTrue(Set(result.pendingImages.keys).isSubset(of: positions), file: file, line: line)
        let mediaIDs = Set(kit.images.map(\.id) + kit.icons.map(\.id))
        XCTAssertTrue(Set(result.pendingImages.values).isSubset(of: mediaIDs), file: file, line: line)
        return result
    }

    func testNavigation() throws {
        var page = WC13Page()
        page.section(hint: .navigation, headings: ["云栈"], buttons: [("登录", "https://example.com/login")],
                     links: (1...10).map { ("栏目\($0)", "#part-\($0)") }, align: "trailing")
        let block = try XCTUnwrap(infer(page.kit).blocks.first)
        XCTAssertEqual(block.preset, "nav")
        XCTAssertEqual(block.layout.arrangement, .bar)
        XCTAssertEqual(block.layout.align, .trailing)
        XCTAssertEqual(block.elements.map(\.kind), [.heading, .links, .button])
        XCTAssertEqual(block.elements[0].text, "云栈")
        XCTAssertEqual(block.elements[1].items.map(\.title), (1...8).map { "栏目\($0)" })
        XCTAssertEqual(block.elements[1].items.last?.href, "#part-8")
        XCTAssertEqual(block.elements[2].href, "https://example.com/login")
    }

    func testSplitHeroBothMediaSides() throws {
        for side in [BlockLayout.MediaSide.start, .end] {
            var page = WC13Page()
            page.section(hint: .navigation, links: [("首页", "#home")])
            let small = page.image(width: 96, height: 80)
            let large = page.image(alt: "协作界面")
            page.section(headings: ["让交付更简单"], h1: true, bodies: ["一个团队，一个工作区。", "状态随时可见。"],
                         caption: "云栈工作区", buttons: [("试用", "#trial"), ("看演示", "#demo"), ("咨询", "mailto:sales@example.com")],
                         images: [small, large], align: "trailing", side: side.rawValue)
            let result = try infer(page.kit)
            let hero = result.blocks[1]
            XCTAssertEqual(hero.preset, "hero-split")
            XCTAssertEqual(hero.layout.mediaSide, side)
            XCTAssertEqual(hero.layout.align, .trailing)
            XCTAssertEqual(hero.elements.prefix(3).map(\.text), ["云栈工作区", "让交付更简单", "一个团队，一个工作区。\n\n状态随时可见。"])
            XCTAssertEqual(hero.elements.filter { $0.kind == .button }.map(\.text), ["试用", "看演示", "咨询"])
            XCTAssertEqual(hero.elements.filter { $0.kind == .button }.map(\.variant), ["primary", "secondary", "secondary"])
            let image = try XCTUnwrap(hero.elements.first { $0.kind == .image })
            XCTAssertEqual(image.alt, "协作界面")
            XCTAssertEqual(result.pendingImages["\(hero.id)/\(image.id)"], large)
            XCTAssertEqual(result.pendingImages.count, 2)
        }
    }

    func testCenteredHeroWithStackedOrSmallImage() throws {
        for (side, width) in [("", 640.0), ("start", 120.0)] {
            var page = WC13Page()
            let photo = page.image(width: width)
            page.section(hint: .hero, headings: ["一处掌握项目"], images: [photo], align: "center", side: side)
            page.section(headings: ["另一个一级标题"], h1: true)
            let result = try infer(page.kit)
            XCTAssertEqual(result.blocks.map(\.preset), ["hero-center", "text"])
            XCTAssertEqual(result.blocks[0].layout.arrangement, .stack)
            XCTAssertEqual(result.blocks[0].layout.align, .center)
            XCTAssertEqual(result.blocks[0].elements.first?.variant, "h1")
            XCTAssertEqual(Array(result.pendingImages.values), [photo])
        }
    }

    func testCardsWithIntroAndPositionedCopy() throws {
        var page = WC13Page()
        let photos = (1...3).map { page.image(alt: "图\($0)") }
        page.section(headings: ["三项功能", "计划", "评审", "交付"], bodies: ["团队常用工具", "排定事项", "汇总意见", "归档成果"],
                     links: [("计划详情", "#plan"), ("评审详情", ""), ("交付详情", "#ship")], images: photos, repeats: [3])
        let result = try infer(page.kit)
        let block = result.blocks[0]
        let group = try XCTUnwrap(block.elements.last)
        XCTAssertEqual(block.preset, "cards")
        XCTAssertEqual(block.layout.columns, 3)
        XCTAssertEqual(block.elements.prefix(2).map(\.text), ["三项功能", "团队常用工具"])
        XCTAssertEqual(group.display, .cards)
        XCTAssertEqual(group.items.map(\.title), ["计划", "评审", "交付"])
        XCTAssertEqual(group.items.map(\.text), ["排定事项", "汇总意见", "归档成果"])
        XCTAssertEqual(group.items.map(\.href), ["#plan", "", "#ship"])
        XCTAssertEqual(group.items.compactMap { result.pendingImages["\(block.id)/\(group.id)/\($0.id)"] }, photos)
    }

    func testGallerySeveralRowsAndLimits() throws {
        var page = WC13Page()
        let photos = (1...14).map { _ in page.image() }
        page.section(headings: ["作品展示"], images: photos, repeats: [7, 7])
        let result = try infer(page.kit)
        let block = result.blocks[0]
        let group = try XCTUnwrap(block.elements.last)
        XCTAssertEqual(block.preset, "gallery")
        XCTAssertEqual(block.layout.columns, 6)
        XCTAssertEqual(group.display, .gallery)
        XCTAssertEqual(group.items.count, WebsiteLimits.itemsPerElement)
        XCTAssertEqual(Set(result.pendingImages.values), Set(photos.prefix(WebsiteLimits.itemsPerElement)))
        XCTAssertTrue(group.items.allSatisfy { $0.title.isEmpty && $0.text.isEmpty })
        XCTAssertTrue(result.notes[0].contains("14 张"))
    }

    func testMetricsPullNumbersFromHeadingsOrBodies() throws {
        var page = WC13Page()
        page.section(headings: ["用数据说话", "98.5% 满意度", "覆盖团队", "24 小时响应"],
                     bodies: ["来自日常反馈", "1,200 家", "工作日服务"], repeats: [3], align: "center")
        let block = try XCTUnwrap(infer(page.kit).blocks.first)
        let items = try XCTUnwrap(block.elements.last?.items)
        XCTAssertEqual(block.preset, "metrics")
        XCTAssertEqual(items.map(\.meta), ["98.5%", "1,200 家", "24 小时"])
        XCTAssertEqual(items.map(\.title), ["满意度", "覆盖团队", "响应"])
        XCTAssertEqual(items.map(\.text), ["来自日常反馈", "", "工作日服务"])
    }

    func testStepsWinOverNumbers() throws {
        var page = WC13Page()
        page.section(headings: ["01. 建立空间", "第二步：邀请同事", "Step 3: 发布成果"],
                     bodies: ["新建项目。", "共享同一份计划。", "生成交付链接。"], repeats: [3])
        let block = try XCTUnwrap(infer(page.kit).blocks.first)
        let items = try XCTUnwrap(block.elements.last?.items)
        XCTAssertEqual(block.preset, "steps")
        XCTAssertEqual(items.map(\.meta), ["01.", "第二步：", "Step 3:"])
        XCTAssertEqual(items.map(\.title), ["建立空间", "邀请同事", "发布成果"])
        XCTAssertEqual(items.map(\.text), ["新建项目。", "共享同一份计划。", "生成交付链接。"])
    }

    func testLogoRowImportsSourceIconsAndSmallImages() throws {
        var page = WC13Page()
        let logo = page.image(width: 120, height: 50, alt: "岸线标识")
        let icons = [page.icon("长桥标识"), page.icon("原野标识")]
        page.section(headings: ["合作团队"], images: [logo], icons: icons, repeats: [3], align: "center")
        let result = try infer(page.kit)
        let block = result.blocks[0]
        let group = try XCTUnwrap(block.elements.last)
        XCTAssertEqual(block.preset, "logos")
        XCTAssertEqual(group.display, .logos)
        XCTAssertEqual(group.items.map(\.alt), ["岸线标识", "长桥标识", "原野标识"])
        XCTAssertEqual(group.items.compactMap { result.pendingImages["\(block.id)/\(group.id)/\($0.id)"] }, [logo] + icons)
    }

    func testFAQRequiresPairedAnswers() throws {
        var page = WC13Page()
        page.section(headings: ["关于工作区", "需要安装吗？", "可以导出吗?"], bodies: ["不需要。", "可以导出。"], repeats: [1])
        page.section(headings: ["何时上线？", "如何加入？"], bodies: ["请联系团队。"])
        let result = try infer(page.kit)
        XCTAssertEqual(result.blocks.map(\.preset), ["faq", "text"])
        XCTAssertEqual(result.blocks[0].layout.columns, 1)
        XCTAssertEqual(result.blocks[0].elements.last?.items.map(\.title), ["需要安装吗？", "可以导出吗?"])
        XCTAssertEqual(result.blocks[0].elements.last?.items.map(\.text), ["不需要。", "可以导出。"])
    }

    func testCTASurfaceNeedsContrastAndShortCopy() throws {
        for (color, surface) in [("#151924", BlockLayout.Surface.inverse), ("#4F46E5", .accent), ("#D9DEDF", .muted), ("#FAFAFA", .plain)] {
            var page = WC13Page()
            page.section(bodies: ["介绍"], background: "#FFFFFF")
            page.section(headings: ["现在开始"], bodies: ["让团队保持同步。"], buttons: [("免费试用", "#trial")],
                         align: "center", background: color)
            page.section(bodies: ["其他说明"], background: "#FFFFFF")
            let block = try infer(page.kit).blocks[1]
            XCTAssertEqual(block.preset, surface == .plain ? "text" : "cta")
            XCTAssertEqual(block.layout.surface, surface)
            XCTAssertEqual(block.elements.last?.href, "#trial")
        }
        var page = WC13Page()
        page.section(bodies: ["介绍"])
        page.section(bodies: [String(repeating: "长", count: 161)], buttons: [("读更多", "#more")], align: "center", background: "#151924")
        XCTAssertEqual(try infer(page.kit).blocks[1].preset, "text")
    }

    func testFooterKeepsEmptyLinksWithoutInventingTargets() throws {
        var page = WC13Page()
        page.section(hint: .footer, bodies: ["云栈团队保留所有权利。"], links: [("条款", "#terms"), ("联系", ""), ("隐私", "https://example.com/privacy")])
        let block = try XCTUnwrap(infer(page.kit).blocks.first)
        XCTAssertEqual(block.preset, "footer")
        XCTAssertEqual(block.elements.map(\.kind), [.links, .text])
        XCTAssertEqual(block.elements[0].items.map(\.href), ["#terms", "", "https://example.com/privacy"])
        XCTAssertEqual(block.elements[1].variant, "small")
        XCTAssertEqual(block.elements[1].text, "云栈团队保留所有权利。")
    }

    func testFallbackSplitAndTextSanitizeFieldLimits() throws {
        var page = WC13Page()
        let photo = page.image(alt: String(repeating: "图", count: 500))
        page.section(headings: [String(repeating: "题", count: 200)], bodies: [String(repeating: "文", count: 2500)],
                     buttons: [("无链接", ""), ("坏链接", "javascript:void(0)")] + (1...30).map { ("操作\($0)", "#go") },
                     images: [photo], repeats: [1], side: "start")
        page.section(bodies: ["无图段落"])
        let result = try infer(page.kit)
        XCTAssertEqual(result.blocks.map(\.preset), ["split", "text"])
        let block = result.blocks[0]
        XCTAssertEqual(block.layout.columns, 1)
        XCTAssertEqual(block.layout.mediaSide, .start)
        XCTAssertEqual(block.elements.count, WebsiteLimits.elementsPerBlock)
        XCTAssertEqual(block.elements[0].text.count, WebsiteLimits.headingLength)
        XCTAssertEqual(block.elements[1].text.count, WebsiteLimits.textLength)
        XCTAssertEqual(Array(block.elements[2...3].map(\.href)), ["", ""])
        XCTAssertEqual(block.elements.last?.alt.count, WebsiteLimits.altLength)
        XCTAssertTrue(result.notes[0].contains("待补链接"))
        XCTAssertEqual(result.blocks[1].elements.map(\.kind), [.text])
        let validation = WebsiteValidation.issues(WebsiteDraft(blocks: result.blocks), availableAssets: [])
        XCTAssertEqual(validation.blocking.map(\.message), ["按钮缺少链接", "按钮缺少链接"])
    }

    func testEmptyOrUnresolvedSectionsUseUnmodifiedBasicWireframe() throws {
        var page = WC13Page()
        page.section(images: ["img_missing"])
        var ids = WebsiteIDGenerator.sequential()
        let expected = BlockPresets.basicWireframe(ids: &ids)
        for kit in [WebsiteSourceKit(), page.kit] {
            let result = try infer(kit)
            XCTAssertEqual(result.blocks, expected)
            XCTAssertTrue(result.pendingImages.isEmpty)
            XCTAssertTrue(result.notes.last?.contains("基础白模") == true)
        }
    }

    func testTruncatesBeyond32SectionsAndRepeatsDeterministically() throws {
        var page = WC13Page()
        for n in 1...34 { page.section(headings: ["段落 \(n)"]) }
        let first = try infer(page.kit)
        XCTAssertEqual(first, try infer(page.kit))
        XCTAssertEqual(first.blocks.count, WebsiteLimits.blocks)
        XCTAssertEqual(first.blocks.last?.elements.first?.text, "段落 32")
        XCTAssertEqual(first.notes.count, 33)
        XCTAssertTrue(first.notes.last?.contains("余下 2 段") == true)
    }

    func testImageOnlyGalleryAndMissingRefs() throws {
        var page = WC13Page()
        let photos = (1...3).map { _ in page.image() }
        page.section(images: photos, repeats: [3])
        page.section(headings: ["能力", "方案一", "不存在", "方案三"], bodies: ["介绍", "第一项", "第二项", "第三项"], images: photos, repeats: [3])
        page.kit.texts.removeAll { $0.text == "不存在" }
        let result = try infer(page.kit)
        XCTAssertEqual(result.blocks.map(\.preset), ["gallery", "cards"])
        XCTAssertEqual(result.pendingImages.count, 6)
        XCTAssertEqual(result.blocks[1].elements.last?.items.map(\.title), ["方案一", "", "方案三"])
        XCTAssertEqual(result.blocks[1].elements.last?.items.map(\.text), ["第一项", "第二项", "第三项"])
    }

    func testCompleteSiteEvidence() throws {
        let page = WC13Page.marketingSite()
        let result = try infer(page.kit)
        XCTAssertEqual(result, try infer(page.kit))
        XCTAssertEqual(result.blocks.map(\.preset), ["nav", "hero-split", "logos", "cards", "metrics", "steps", "gallery", "faq", "cta", "footer"])
        // 模拟调用方填回合法引用，验证示例在导入图片后不受内容门禁阻断。
        var draft = WebsiteDraft(blocks: result.blocks)
        var assets: Set<String> = []
        for b in draft.blocks.indices {
            let blockID = draft.blocks[b].id
            for e in draft.blocks[b].elements.indices {
                var element = draft.blocks[b].elements[e]
                let key = "\(blockID)/\(element.id)"
                if let photo = result.pendingImages[key] {
                    element.asset = "asset:fixture/\(photo)"
                    assets.insert("asset:fixture/\(photo)")
                }
                for i in element.items.indices {
                    if let photo = result.pendingImages["\(key)/\(element.items[i].id)"] {
                        element.items[i].asset = "asset:fixture/\(photo)"
                        assets.insert("asset:fixture/\(photo)")
                    }
                }
                draft.blocks[b].elements[e] = element
            }
        }
        XCTAssertTrue(WebsiteValidation.issues(draft, availableAssets: assets).blocking.isEmpty)
        let evidenceURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../../docs/evidence/WC13/示例推断.md").standardizedFileURL
        let actual = WC13Page.evidence(result)
        if ProcessInfo.processInfo.environment["WC13_UPDATE_EVIDENCE"] == "1" {
            try actual.write(to: evidenceURL, atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(actual, try String(contentsOf: evidenceURL, encoding: .utf8))
    }
}
