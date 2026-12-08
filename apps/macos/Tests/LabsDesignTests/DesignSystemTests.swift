import XCTest
@testable import LabsDesign

final class DesignSystemTests: XCTestCase {
    func testReferenceGeometry() {
        XCTAssertEqual(Labs.sidebarWidth, 188)
        XCTAssertEqual(Labs.rowHeight, 30)
        XCTAssertEqual(Labs.pagePadding, 28)
        XCTAssertEqual(Labs.cardWidth, 270)
        XCTAssertEqual(Labs.coverHeight, 148)
        XCTAssertEqual(Labs.controlHeight, 32)
        XCTAssertEqual(Labs.gridGap, 20)
    }

    func testGalleryFitsSmallestWindow() {
        let content = CGFloat(980) - Labs.sidebarWidth - 2 * Labs.pagePadding
        XCTAssertGreaterThanOrEqual(content, 2 * Labs.cardWidth + Labs.gridGap)
        XCTAssertLessThanOrEqual(Labs.sheetWidth, 980)
    }

    func testMotionIsBoundedAndDoesNotAccumulateDelay() {
        XCTAssertEqual(LabsMotion.fast, 0.20)
        XCTAssertEqual(LabsMotion.base, 0.30)
        XCTAssertEqual(LabsMotion.slow, 0.46)
        XCTAssertEqual(LabsMotion.stagger(-1), 0)
        XCTAssertEqual(LabsMotion.stagger(100), LabsMotion.stagger(8))
        XCTAssertLessThanOrEqual(LabsMotion.stagger(100), 0.3)
        XCTAssertGreaterThanOrEqual(LabsMotion.pressScale, 0.97)
        XCTAssertLessThanOrEqual(LabsMotion.hoverLift, 2)
    }
}
