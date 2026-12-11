import XCTest
import LabsWebsiteCore
@testable import LabsWebsiteRender

/// WC00 占位：确认 Render target 可链接 Core 与风格资源。WC02 在本目录补全测试。
final class WC00RenderContractTests: XCTestCase {
    func testPaths() {
        XCTAssertEqual(SiteFiles.htmlPath, "index.html")
        XCTAssertEqual(SiteFiles.cssPath, "css/site.css")
        XCTAssertFalse(SiteStyles.all.isEmpty)
    }
}
