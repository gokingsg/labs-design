import ImageIO
import XCTest
@testable import LabsWebCapture

final class CP8BackgroundTests: XCTestCase {
    @MainActor func testSVGSpriteIsCroppedWithoutForegroundAndSimpleGradientStaysEditable() async throws {
        let fixture = try await CP2WebFixture.load("cp8-background.html", in: self)
        defer { fixture.close() }
        let output = try await WKPageSerializer().serialize(fixture.view, viewport: .pc)
        let dom = try XCTUnwrap(JSONSerialization.jsonObject(with: output.dom) as? [String: Any])
        func find(_ name: String, in node: [String: Any]) -> [String: Any]? {
            if node["name"] as? String == name { return node }
            return (node["children"] as? [[String: Any]] ?? []).lazy.compactMap { find(name, in: $0) }.first
        }
        let root = try XCTUnwrap(dom["root"] as? [String: Any])
        let sprite = try XCTUnwrap(find("div#sprite", in: root)?["styles"] as? [String: Any])
        let tile = try XCTUnwrap((sprite["bgSnapshot"] as? [[String: Any]])?.first)
        let path = try XCTUnwrap(tile["file"] as? String)
        XCTAssertTrue(path.hasPrefix("/web-assets/"))
        let asset = try XCTUnwrap(output.assets[String(path.dropFirst("/web-assets/".count))])
        XCTAssertEqual(asset.mime, "image/png")
        let data = try XCTUnwrap(Data(base64Encoded: asset.data))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 40)
        XCTAssertEqual(image.height, 30)
        let pixel = try XCTUnwrap(CaptureArchiveImage.context(width: 1, height: 1))
        pixel.draw(image, in: CGRect(x: -10, y: -15, width: 40, height: 30))
        let rgba = try XCTUnwrap(pixel.data?.assumingMemoryBound(to: UInt8.self))
        XCTAssertLessThan(rgba[0], 30)
        XCTAssertLessThan(rgba[1], 30, "前景子层不能被混入纹理")
        XCTAssertGreaterThan(rgba[2], 220, "只保留 SVG 雪碧图的蓝色切片")
        let gradient = try XCTUnwrap(find("div#simple", in: root)?["styles"] as? [String: Any])
        XCTAssertNotNil(gradient["gradient"])
        XCTAssertNil(gradient["bgSnapshot"])
        XCTAssertEqual(output.warnings, ["1 个复杂背景无法保留纹理，使用简化样式。"])
        let sampleCount = try await CaptureScript.run(fixture.view,
            "return String(document.querySelectorAll('dw-background').length);", world: CaptureScript.isolated)
        XCTAssertEqual(sampleCount, "0")
    }
}
