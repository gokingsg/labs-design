import AppKit
import LabsProjectStore
import LabsWebCapture
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
struct WC06Fixture {
    let directory: URL
    let folder: ProjectFolder
    let project: WebsiteProject
    let model: WebsiteCanvasModel

    init(store: FileWebsiteStore = FileWebsiteStore(), writable: Bool = true) throws {
        var package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while package.lastPathComponent != "macos" { package.deleteLastPathComponent() }
        directory = package.appendingPathComponent(".build/wc06-tmp/\(UUID().uuidString)")
        folder = try ProjectFolder.create(at: directory.appendingPathComponent("项目"), name: "设计开放日",
                                          id: "00000000-0000-4000-8000-000000000006")
        project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root,
                                 style: folder.manifest.style, writable: writable)
        model = WebsiteCanvasModel(store: store, pipeline: { WC06Pipeline() }, exporter: WC06Exporter(), ids: .sequential())
        model.saveDelay = .zero
        model.open(project)
    }

    func clean() {
        model.close()
        try? FileManager.default.removeItem(at: directory)
    }

    func image(_ name: String, seed: UInt8, height: Int = 42) throws -> URL {
        let file = directory.appendingPathComponent(name + ".png")
        try Self.png(seed: seed, height: height).write(to: file)
        return file
    }

    static func png(seed: UInt8, height: Int = 42) throws -> Data {
        let width = 64
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32))
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                bytes[i] = seed &+ UInt8(x / 2)
                bytes[i + 1] = (255 &- seed) &+ UInt8(y % 64)
                bytes[i + 2] = seed ^ UInt8((x + y) % 256)
                bytes[i + 3] = 255
            }
        }
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    func capture() throws -> CaptureRecord {
        let summary = CaptureViewSummary(width: 64, height: 124, screenshot: CaptureViewport.pc.screenshotName,
                                         thumbnail: CaptureViewport.pc.thumbnailName, stats: [:], fonts: [], assetCount: 0, warnings: [])
        var mobile = summary
        mobile.screenshot = CaptureViewport.mobile.screenshotName
        mobile.thumbnail = CaptureViewport.mobile.thumbnailName
        let manifest = CaptureManifest(id: "wc06-capture", url: "https://example.com/design", finalURL: "https://example.com/design",
                                       title: "设计开放日参考", headings: [], capturedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                       mode: .quick, scripts: false, status: .ok, views: ["pc": summary, "mobile": mobile],
                                       warnings: [], failures: [], notes: "示意数据：离屏测试夹具", engine: "测试夹具")
        let output = try CaptureOutput(manifest: manifest, figmaImport: Data(),
                                       screenshots: [.pc: Self.png(seed: 95, height: 124), .mobile: Self.png(seed: 165, height: 124)], thumbnails: [:])
        return try FileCaptureStore().save(output, in: .project(root: project.root))
    }
}

private struct WC06Pipeline: WebsitePipelining {
    func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        throw WebsiteError("测试夹具不执行渲染。")
    }
}

private struct WC06Exporter: WebsiteExporting {
    func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
        throw WebsiteError("测试夹具不执行导出。")
    }
}
