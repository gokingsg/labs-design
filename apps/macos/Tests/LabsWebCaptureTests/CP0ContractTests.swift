import XCTest
@testable import LabsWebCapture

/// CP0：契约里的网址规则与常量。
final class CP0ContractTests: XCTestCase {
    func testNormalizeAddsSchemeAndKeepsPath() throws {
        XCTAssertEqual(try CaptureURLPolicy.normalize("  example.com/a?b=1 ").absoluteString, "https://example.com/a?b=1")
        XCTAssertEqual(try CaptureURLPolicy.normalize("http://www.example.com").absoluteString, "http://www.example.com")
    }

    func testRejectsNonPublicOrUnsafe() {
        for input in ["", "ftp://example.com", "https://user:pw@example.com", "https://example.com:8080", "localhost",
                      "https://intranet", "https://a.local", "https://b.test", "http://127.0.0.1", "http://10.1.2.3",
                      "http://192.168.0.8", "http://[::1]", "javascript:alert(1)", "file:///etc/hosts"] {
            XCTAssertThrowsError(try CaptureURLPolicy.normalize(input), input)
        }
    }

    func testReservedIPv4Blocks() {
        XCTAssertTrue(CaptureURLPolicy.isReservedIPv4("172.20.1.1"))
        XCTAssertTrue(CaptureURLPolicy.isReservedIPv4("100.64.0.1"))
        XCTAssertTrue(CaptureURLPolicy.isReservedIPv4("224.0.0.1"))
        XCTAssertFalse(CaptureURLPolicy.isReservedIPv4("93.184.216.34"))
        XCTAssertFalse(CaptureURLPolicy.isReservedIPv4("172.32.0.1"))
        XCTAssertFalse(CaptureURLPolicy.isReservedIPv4("example.com"))
    }

    func testViewportsMatchWebVersion() {
        XCTAssertEqual(CaptureViewport.pc.size, CGSize(width: 1440, height: 900))
        XCTAssertEqual(CaptureViewport.mobile.size, CGSize(width: 375, height: 812))
        XCTAssertEqual(CaptureSizes.all.viewports, [.pc, .mobile])
    }

    func testManifestRoundTrip() throws {
        let manifest = CaptureManifest(id: "c1", url: "https://example.com", finalURL: "https://example.com/", title: "示例",
                                       headings: ["标题"], capturedAt: Date(timeIntervalSince1970: 1_800_000_000), mode: .quick,
                                       scripts: true, status: .ok, views: [:], warnings: [], failures: [], notes: "", engine: "WKWebView")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(CaptureManifest.self, from: encoder.encode(manifest)), manifest)
    }
}
