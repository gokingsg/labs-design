import XCTest
@testable import LabsDesign

final class ElementCatalogTests: XCTestCase {
    func testMotionCatalogMatchesReferencePage() {
        // E4 实机元素库「动效」分类可见 16 项。
        let motion = ElementCatalog.items.filter { $0.category == .motion }
        XCTAssertEqual(motion.count, 16)
        XCTAssertEqual(Set(ElementCatalog.items.map(\.id)).count, ElementCatalog.items.count)
        XCTAssertEqual(Set(ElementCatalog.items.map(\.kind)), Set(ElementKind.allCases))
    }

    func testEveryCategoryHasItems() {
        for category in ElementCategory.allCases {
            XCTAssertFalse(ElementCatalog.filter(category: category.rawValue, search: "").isEmpty, category.rawValue)
        }
        XCTAssertEqual(ElementCatalog.filterLabels.first, "全部")
    }

    func testFilterAndSections() {
        XCTAssertEqual(ElementCatalog.filter(category: "全部", search: "骨架").map(\.kind), [.skeletonSwap, .shimmer])
        XCTAssertEqual(ElementCatalog.filter(category: "配色", search: "骨架"), [])
        XCTAssertEqual(ElementCatalog.sections(category: "全部", search: "").map(\.category), ElementCategory.allCases)
        XCTAssertEqual(ElementCatalog.sections(category: "字体", search: "  ").map(\.category), [.type])
        XCTAssertTrue(ElementCatalog.sections(category: "全部", search: "不存在的关键词").isEmpty)
    }
}
