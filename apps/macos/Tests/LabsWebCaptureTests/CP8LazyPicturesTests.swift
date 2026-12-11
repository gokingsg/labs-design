import XCTest
@testable import LabsWebCapture

final class CP8LazyPicturesTests: XCTestCase {
    @MainActor func testOnlyDeclaredEmptyPictureUsesItsWorkingFallback() async throws {
        let fixture = try await CP2WebFixture.load("cp8-picture.html", in: self, scripts: false)
        defer { fixture.close() }
        func widths() async throws -> String? {
            try await CaptureScript.run(fixture.view, "return Array.from(document.images, i => i.naturalWidth).join(',');",
                                         world: CaptureScript.isolated)
        }
        let before = try await widths()
        XCTAssertEqual(before, "1,1,1")
        let scriptURL = CP7Smoke.repository.appendingPathComponent("apps/macos/Sources/LabsWebCapture/Resources/scripts/capture-state.js")
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        _ = try await CaptureScript.run(fixture.view, script + "\ninstallCaptureState(); await __labsCapture.stabilize();",
                                        world: CaptureScript.isolated)
        let after = try await widths()
        XCTAssertEqual(after, "40,1,1")
        let output = try await WKPageSerializer().serialize(fixture.view, viewport: .pc)
        let dom = try XCTUnwrap(JSONSerialization.jsonObject(with: output.dom) as? [String: Any])
        let root = try XCTUnwrap(dom["root"] as? [String: Any])
        func walk(_ node: [String: Any]) -> [[String: Any]] {
            [node] + (node["children"] as? [[String: Any]] ?? []).flatMap(walk)
        }
        let target = try XCTUnwrap(walk(root).first { $0["name"] as? String == "img 可恢复的图片" })
        let file = try XCTUnwrap(target["src"] as? String)
        XCTAssertEqual(output.assets[String(file.dropFirst("/web-assets/".count))]?.mime, "image/png")
        XCTAssertEqual((target["contentRect"] as? [String: Double])?["w"], 40)
    }
}
