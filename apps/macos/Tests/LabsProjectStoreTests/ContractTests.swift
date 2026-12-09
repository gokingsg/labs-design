import Foundation
import XCTest
@testable import LabsProjectStore

/// A0 契约：JSON 形状固定，A1 实现不得改。
final class ContractTests: XCTestCase {
    func testOriginJSONShapeRoundTrips() throws {
        let origins: [AssetOrigin] = [
            .canvasRun(projectID: "p", workflow: "主视觉", runID: "r", nodeID: "m1"), .upload(filename: "a.png"), .upload(filename: nil),
            .capture(url: "https://example.com"), .website(projectID: "p", version: 3, artifact: "hero-1440.png"),
            .reference(projectID: nil, projectName: nil, assetID: "ast_1"), .legacyImport(source: "workspace.json", legacyID: "x")]
        for origin in origins {
            let data = try JSONEncoder().encode(origin)
            XCTAssertEqual(try JSONDecoder().decode(AssetOrigin.self, from: data), origin)
        }
        let json = String(decoding: try JSONEncoder().encode(origins[0]), as: UTF8.self)
        XCTAssertTrue(json.contains("\"type\":\"canvasRun\"") && json.contains("\"runId\":\"r\""))
        XCTAssertThrowsError(try JSONDecoder().decode(AssetOrigin.self, from: Data(#"{"type":"future"}"#.utf8)))
    }

    func testAssetReferenceString() {
        XCTAssertEqual(AssetReference("asset:library/ast_1"), AssetReference(destination: .library, assetID: "ast_1"))
        XCTAssertEqual(AssetReference("asset:EC71/ast_2")?.destination, .project("EC71"))
        XCTAssertEqual(AssetReference(destination: .project("p"), assetID: "a").string, "asset:p/a")
        for bad in ["asset:", "asset:p", "asset:/a", "asset:p/", "asset:p/a/b", "data:image/png;base64,AA"] { XCTAssertNil(AssetReference(bad), bad) }
    }

    func testFolderFollowsOrigin() {
        XCTAssertEqual(AssetFolder.for(.canvasRun(projectID: "p", workflow: "w", runID: "r", nodeID: "n")), .picked)
        XCTAssertEqual(AssetFolder.for(.reference(projectID: "p", projectName: nil, assetID: "a")), .linked)
        XCTAssertEqual(AssetFolder.for(.upload(filename: nil)), .reference)
    }
}
