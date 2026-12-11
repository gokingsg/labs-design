import ImageIO
import WebKit
import XCTest
@testable import LabsWebCapture

final class CP2AssetArchiveTests: XCTestCase {
    // 只用于离线测试的已知字节；下载器不会访问这些示例主机。
    private static let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p1sAAAAASUVORK5CYII="
    private static let publicIPv4 = "93.184.216.34"

    @MainActor
    func testBlobUsesWebKitFetchWithoutNativeNetwork() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self)
        defer { fixture.close() }
        _ = try await CaptureScript.run(fixture.view, """
            const view = document.createElement('img');
            view.src = URL.createObjectURL(new Blob([Uint8Array.from(atob(base64), c => c.charCodeAt(0))], {type: 'image/png'}));
            view.width = view.height = 10;
            document.body.append(view);
            await view.decode();
            """, arguments: ["base64": Self.png], world: .page)
        let blockedNetwork = CaptureAssetNetwork(resolve: { _ in
            XCTFail("Blob 不应触发 DNS 解析"); return []
        }, download: { _ in
            XCTFail("Blob 不应经 URLSession 下载"); throw CaptureImageError.unavailable
        })
        let result = try await WKPageSerializer(network: blockedNetwork, pageFetch: CapturePageImageFetch.load)
            .serialize(fixture.view, viewport: .pc)
        XCTAssertEqual(result.stats["images"], 1)
        XCTAssertEqual(result.assets.values.first?.data, Self.png)
        XCTAssertEqual(result.assets.count, 1)
        XCTAssertTrue(result.warnings.isEmpty)
    }

    @MainActor
    func testArchivePrefersPageFetchThenUsesFourWorkersAndDeduplicatesBytes() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self)
        defer { fixture.close() }
        let sample = try XCTUnwrap(Data(base64Encoded: Self.png))
        let probe = CP2RequestProbe()
        let network = CaptureAssetNetwork(resolve: { host in
            host == "denied.example.com" ? [Self.publicIPv4, "192.168.1.5"] : [Self.publicIPv4]
        }, download: { request in
            try await probe.download(request, data: sample)
        })
        let archive = CaptureDOMArchive(network: network) { _, url in
            await probe.page(url)
            if url.path == "/page.png" { return CaptureImageInput(data: sample, mime: "application/octet-stream") }
            return nil
        }
        let refs = (1...7).map { "https://example.com/\($0).png" }
        var children = (refs + ["https://example.com/page.png", refs[0], "https://denied.example.com/no.png"])
            .map { ["type": "image", "remote": $0, "src": "unused", "asset": "unused"] }
        children.append(["type": "image", "asset": "white"])
        var dom: [String: Any] = [
            "root": ["type": "element", "styles": ["bgImage": refs[0]], "children": children],
            "assets": [["id": "white", "data": "data:image/png;base64,\(Self.png)"]],
        ]
        var files = CaptureArchivedFiles()
        let missed = try await archive.archiveImages(in: &dom, webView: fixture.view, files: &files)
        XCTAssertEqual(missed, 1)
        XCTAssertEqual(files.assets.count, 1)
        let filesKey = try XCTUnwrap(files.assets.keys.first)
        let root = try XCTUnwrap(dom["root"] as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(dom["assets"] as? [Any]).isEmpty)
        XCTAssertEqual((root["styles"] as? [String: String])?["bgImage"], "/web-assets/" + filesKey)
        let rewritten = try XCTUnwrap(root["children"] as? [[String: String]])
        XCTAssertEqual(rewritten.count, 11)
        XCTAssertEqual(Set(rewritten.compactMap { $0["src"] }), ["/web-assets/" + filesKey])
        XCTAssertNil(rewritten[9]["src"])
        XCTAssertTrue(rewritten.allSatisfy { $0["remote"] == nil && $0["asset"] == nil })
        let requests = await probe.requests
        XCTAssertEqual(Set(requests.compactMap { $0.url?.absoluteString }), Set(refs))
        XCTAssertEqual(requests.count, refs.count, "同一 URL 并发只下载一次")
        let pageCalls = await probe.pageCalls
        XCTAssertEqual(Set(pageCalls.map(\.host)), ["example.com"], "DNS 拒绝应发生在 WebKit fetch 之前")
        XCTAssertEqual(Set(pageCalls.map(\.path)), Set((1...7).map { "/\($0).png" } + ["/page.png"]))
        let peak = await probe.peak
        XCTAssertLessThanOrEqual(peak, 4)
        XCTAssertGreaterThan(peak, 1)
        print("CP2 假下载：\(requests.count) 次原生兜底，峰值 \(peak) 并发，独立素材 \(files.assets.count) 个")
    }

    func testRedirectRechecksDNSAndScopesRefererAndCookies() async throws {
        let probe = CP2RequestProbe()
        let sample = try XCTUnwrap(Data(base64Encoded: Self.png))
        let network = CaptureAssetNetwork(resolve: { host in
            host == "private.example.com" ? [Self.publicIPv4, "::ffff:127.0.0.1"] : [Self.publicIPv4]
        }, download: { request in
            await probe.record(request)
            switch request.url?.path {
            case "/allowed/start": return CaptureHTTPImage(status: 302, location: "https://cdn.example.net/ok.png")
            case "/allowed/block": return CaptureHTTPImage(status: 302, location: "https://private.example.com/x")
            default: return CaptureHTTPImage(status: 200, mime: "image/png", data: sample)
            }
        })
        let page = try XCTUnwrap(URL(string: "https://example.com/story?q=1#fragment"))
        let cookies = try [cookie("session", host: "example.com", path: "/allowed", secure: true),
                           cookie("wrongPath", host: "example.com", path: "/allowed-other"),
                           cookie("crossSite", host: "cdn.example.net", path: "/")]
        let start = try XCTUnwrap(URL(string: "https://example.com/allowed/start"))
        let value = try await network.load(start, pageURL: page, cookies: cookies)
        XCTAssertEqual(value.data, sample)
        var seen = await probe.requests
        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "Referer"), "https://example.com/story?q=1")
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "Cookie"), "session=fixture")
        XCTAssertEqual(seen.first?.timeoutInterval, 10)
        XCTAssertNil(seen.last?.value(forHTTPHeaderField: "Cookie"))
        do {
            let blockURL = try XCTUnwrap(URL(string: "https://example.com/allowed/block"))
            _ = try await network.load(blockURL, pageURL: page, cookies: cookies)
            XCTFail("不得下载重定向到非公开网络的素材")
        } catch let error as CaptureError {
            XCTAssertEqual(error, .blocked("图片地址解析到非公开网络。"))
        }
        seen = await probe.requests
        XCTAssertEqual(seen.compactMap { $0.url?.host }, ["example.com", "cdn.example.net", "example.com"])
        for rejected in ["10.0.0.2", "192.0.2.1", "127.0.0.1", "::1", "fe80::1", "2001:db8::1", "::ffff:93.184.216.34", "not-an-ip"] {
            XCTAssertFalse(CaptureAssetNetwork.isPublicAddress(rejected), rejected)
        }
        XCTAssertTrue(CaptureAssetNetwork.isPublicAddress("2606:4700:4700::1111"))
    }

    @MainActor
    func testViewAssetBudgetIsFatalAndSingleImageLimitIsPerReference() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self)
        defer { fixture.close() }
        let archive = CaptureDOMArchive(network: CaptureAssetNetwork(resolve: { _ in [Self.publicIPv4] }, download: { request in
            let marker = UInt8(request.url?.lastPathComponent ?? "") ?? 0
            var stub = Data([137, 80, 78, 71, 13, 10, 26, 10])
            stub.append(Data(repeating: marker, count: 5 * 1024 * 1024 - stub.count))
            return CaptureHTTPImage(status: 200, mime: "image/png", data: stub)
        }), pageFetch: { _, _ in nil })
        var dom: [String: Any] = ["root": ["type": "element", "children": (1...4).map {
            ["type": "image", "remote": "https://example.com/\($0)"]
        }]]
        var files = CaptureArchivedFiles()
        do {
            _ = try await archive.archiveImages(in: &dom, webView: fixture.view, files: &files)
            XCTFail("累计超过 18 MB 必须中止画板，而不是计为图片缺失")
        } catch let error as CaptureError {
            XCTAssertEqual(error, .loadFailed("超过单个画板的素材大小限制。"))
        }
        let input = try CaptureArchiveImage.dataURL("data:image/gif,GIF89a%00%FF")
        XCTAssertEqual(input.data, Data([71, 73, 70, 56, 57, 97, 0, 255]))
        XCTAssertThrowsError(try CaptureArchiveImage.dataURL("data:image/svg+xml," + String(repeating: "x", count: CaptureArchiveImage.byteLimit + 1)))
    }

    func testImageIOConvertsAVIFBMPAndICO() async throws {
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        for (ext, mime, width) in [("avif", "image/avif", 14), ("bmp", "image/bmp", 14), ("ico", "image/x-icon", 16)] {
            let url = root.appendingPathComponent("tests/fixtures/capture/serialize/sample.\(ext)")
            let input = CaptureImageInput(data: try Data(contentsOf: url), mime: mime)
            let png = try await CaptureArchiveImage.normalize(input)
            XCTAssertEqual(png.mime, "image/png")
            XCTAssertEqual(png.ext, "png")
            let source = try XCTUnwrap(CGImageSourceCreateWithData(png.data as CFData, nil), ext)
            XCTAssertEqual(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width, width, ext)
        }
    }

    private func cookie(_ name: String, host: String, path: String, secure: Bool = false) throws -> HTTPCookie {
        var fields: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "fixture", .domain: host, .path: path]
        if secure { fields[.secure] = "TRUE" }
        return try XCTUnwrap(HTTPCookie(properties: fields))
    }
}

private actor CP2RequestProbe {
    private(set) var requests: [URLRequest] = []
    private(set) var pageCalls: [URL] = []
    private(set) var peak = 0
    private var active = 0

    func record(_ request: URLRequest) { requests.append(request) }
    func page(_ url: URL) { pageCalls.append(url) }

    func download(_ request: URLRequest, data: Data) async throws -> CaptureHTTPImage {
        record(request)
        active += 1
        peak = max(active, peak)
        defer { active -= 1 }
        try await Task.sleep(for: .milliseconds(90))
        return CaptureHTTPImage(status: 200, mime: "image/png", data: data)
    }
}
