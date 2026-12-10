import LabsGraphCore
import XCTest
@testable import LabsDesign

/// 左侧栏按用途分类（用户确认 2026-12-10）：只放已接入的节点，不放「输出 · 结果」，每个节点只出现一次。
@MainActor
final class CanvasSidebarTests: XCTestCase {
    private let nodeCategories: [CanvasSidebarCategory] = [.input, .generate, .edit, .brand]

    func testEveryAvailableNodeAppearsOnceAndUnavailableNeverShows() {
        let shown = nodeCategories.flatMap { CanvasSidebarCatalog.sections($0, query: "").flatMap(\.nodes).map(\.id) }
        XCTAssertEqual(shown.count, Set(shown).count, "每个节点只放一处")
        XCTAssertFalse(shown.contains("io.output"), "侧栏不放输出节点")
        let expected = NodeCatalog.standard.all.filter {
            $0.id != "io.output" && !NodeCatalog.isInternal($0.id) && $0.executor != .unavailable
        }.map(\.id)
        XCTAssertEqual(Set(shown), Set(expected), "已接入的节点都要能找到")
        for id in shown { XCTAssertNotEqual(NodeCatalog.standard.definition(id)?.executor, .unavailable, id) }
        XCTAssertNil(CanvasSidebarCatalog.available("M3"), "未接入的不显示")
    }

    func testCategoriesByPurposeWithShortTitles() throws {
        let generate = CanvasSidebarCatalog.sections(.generate, query: "")
        XCTAssertEqual(generate.map(\.title), ["图像", "测试"])
        XCTAssertEqual(generate[0].nodes.map(CanvasSidebarCatalog.shortTitle), ["Brief 与 KV 草案", "视觉精修", "细节强化"])
        XCTAssertEqual(CanvasSidebarCatalog.sections(.input, query: "").first?.nodes.map(\.id),
                       ["io.brief", "io.style", "io.character", "io.image", "prompt.creative"])
        let titles = nodeCategories.flatMap { CanvasSidebarCatalog.sections($0, query: "").flatMap(\.nodes) }
            .map(CanvasSidebarCatalog.shortTitle)
        XCTAssertEqual(titles.count, Set(titles).count, "卡片短名不重复")
        XCTAssertFalse(titles.contains { $0.contains("M1") || $0.hasPrefix("输入") }, "卡片不显示编号与前缀")
        XCTAssertEqual(CanvasSidebarCategory.input.title, "输入")
    }

    func testSearchAcrossCategoriesAndWithinOne() {
        XCTAssertEqual(CanvasSidebarCatalog.search("精修").map(\.id), ["M2", "io.m2lab"])
        XCTAssertEqual(CanvasSidebarCatalog.search("ppt").count, 3)
        XCTAssertTrue(CanvasSidebarCatalog.search("结果").isEmpty, "输出节点不在侧栏")
        XCTAssertTrue(CanvasSidebarCatalog.search("  ").isEmpty)
        XCTAssertEqual(CanvasSidebarCatalog.sections(.edit, query: "svg").flatMap(\.nodes).map(\.id), ["image.vectorize"])
    }

    func testRecentAndSavedMemory() throws {
        let suite = "labs.sidebar.test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = CanvasSidebarMemory(defaults: defaults)
        for id in ["io.brief", "M1", "io.brief"] { memory.used(id) }
        XCTAssertEqual(memory.recent, ["io.brief", "M1"], "最近使用去重、最新在前")
        for index in 0..<20 { memory.used("x\(index)") }
        XCTAssertEqual(memory.recent.count, CanvasSidebarMemory.recentLimit)
        memory.toggleSaved("M2")
        XCTAssertEqual(CanvasSidebarMemory(defaults: defaults).saved, ["M2"], "收藏持久保存")
        memory.toggleSaved("M2")
        XCTAssertTrue(memory.saved.isEmpty)
    }
}
