#if DEBUG
import AppKit
import CryptoKit
import LabsWebCapture
import SwiftUI
import WebKit

/// 只用于开发预览与离线测试。目录由调用方提供，不使用应用数据目录。
@MainActor
final class CapturePreviewEngine: WebCaptureEngine {
    var partial = false
    var beforeCompletion: @MainActor () async throws -> Void = {}
    private(set) var lastRequest: CaptureRequest?
    private(set) var lastDataStore: WKWebsiteDataStore?

    func capture(_ request: CaptureRequest, dataStore: WKWebsiteDataStore?,
                 progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> CaptureOutput {
        lastRequest = request
        lastDataStore = dataStore
        let first = request.sizes.viewports[0]
        progress(.loading(first))
        progress(.stabilizing(first))
        try await beforeCompletion()
        progress(.screenshot(first))
        progress(.serializing(first))
        progress(.archiving(first))
        let viewports: [CaptureViewport] = partial ? [.mobile] : request.sizes.viewports
        var screenshots: [CaptureViewport: Data] = [:], thumbnails: [CaptureViewport: Data] = [:]
        var summaries: [String: CaptureViewSummary] = [:]
        var views: [String: [String: Any]] = [:]
        let art = try Self.artwork(.pc, thumbnail: true)
        let digest = SHA256.hash(data: art).map { String(format: "%02x", $0) }.joined()
        for viewport in viewports {
            let screenshot = try Self.artwork(viewport, thumbnail: false)
            let thumb = try Self.artwork(viewport, thumbnail: true)
            screenshots[viewport] = screenshot
            thumbnails[viewport] = thumb
            summaries[viewport.rawValue] = .init(width: viewport.size.width, height: viewport.size.height * 2,
                screenshot: viewport.screenshotName, thumbnail: viewport.thumbnailName,
                stats: ["elements": 48, "texts": 21, "images": 5, "svgs": 4, "regions": 2],
                fonts: ["PingFang SC", "Inter"], assetCount: 1, warnings: partial ? ["示意：移动端长图到达截取上限。"] : [])
            views[viewport.rawValue] = ["dom": ["children": []], "assets": [digest + ".png": [
                "sha256": digest, "mime": "image/png", "bytes": art.count, "data": art.base64EncodedString()]]]
        }
        let manifest = CaptureManifest(id: UUID().uuidString, url: request.url.absoluteString, finalURL: request.url.absoluteString,
            title: partial ? "山间工作室 · 移动端" : "山间工作室", headings: [], capturedAt: Date(timeIntervalSince1970: 1_797_000_000),
            mode: request.mode, scripts: request.scripts, status: partial ? .partial : .ok, views: summaries,
            warnings: [], failures: partial ? ["示意：桌面网页连接超时，已保留移动端。"] : [],
            notes: "示意数据，仅用于界面预览，不是真实网页抓取。", engine: "示意数据")
        let figma = try JSONSerialization.data(withJSONObject: ["format": "labs-figma-capture/1", "url": manifest.url,
            "title": manifest.title, "headings": [], "views": views])
        return .init(manifest: manifest, figmaImport: figma, screenshots: screenshots, thumbnails: thumbnails)
    }

    private static func artwork(_ viewport: CaptureViewport, thumbnail: Bool) throws -> Data {
        let scale: CGFloat = viewport == .pc ? 2 : 1
        let width = viewport.size.width / scale
        let height = viewport.size.height / scale * (thumbnail ? 1 : 2)
        let renderer = ImageRenderer(content: CapturePreviewArtwork(mobile: viewport == .mobile)
            .frame(width: width, height: height, alignment: .top).background(Labs.paper).clipped()
            .environment(\.colorScheme, .light))
        renderer.scale = thumbnail ? (viewport == .pc ? 400 : 195) / width : scale
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CaptureError.io("无法生成示意截图。")
        }
        return data
    }
}

private struct CapturePreviewArtwork: View {
    let mobile: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            HStack {
                Text("山间工作室").font(Labs.bodyMedium)
                Spacer()
                LabsBadge(text: "示意数据", tone: .accent)
            }
            VStack(alignment: .leading, spacing: Labs.radiusL) {
                Text("设计笔记 / 01").font(Labs.caption).foregroundStyle(Labs.muted)
                Text("让设计留有余地").font(Labs.pageTitle)
                Text("关于日常、材料与秩序的几次练习。").font(Labs.body).foregroundStyle(Labs.muted)
                RoundedRectangle(cornerRadius: Labs.radiusL).fill(Labs.sand)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(Labs.clay).padding(Labs.pagePadding)
                    }.frame(height: mobile ? Labs.coverHeight * 1.6 : Labs.coverHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            }.padding(Labs.pagePadding).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusL))
            ForEach(["材料速写", "光线与布局", "留白的尺度", "设计日记"], id: \.self) { title in
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Divider()
                    Text(title).font(Labs.title)
                    Text("山间工作室 · 网页示意内容").font(Labs.caption).foregroundStyle(Labs.muted)
                }.padding(.vertical, Labs.radiusS)
            }
            Spacer(minLength: 0)
        }.padding(Labs.pagePadding).foregroundStyle(Labs.ink)
    }
}

/// 临时目录写示意产物，索引保留在内存，不模拟 CP3 的持久化策略。
final class CapturePreviewStore: CaptureStore, @unchecked Sendable {
    private struct Entry { let location: CaptureLocation; let record: CaptureRecord; let manifest: CaptureManifest; let folder: URL }
    private let lock = NSLock()
    private let root: URL
    private var entries: [Entry] = []

    init(root: URL) { self.root = root }

    func save(_ output: CaptureOutput, in location: CaptureLocation) throws -> CaptureRecord {
        let manifest = output.manifest
        guard manifest.notes.hasPrefix("示意数据") else { throw CaptureError.io("预览存储只接受示意数据。") }
        let folder = root.appendingPathComponent(manifest.id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try output.figmaImport.write(to: folder.appendingPathComponent(CaptureLayout.figmaImportFile))
        for (viewport, data) in output.screenshots { try data.write(to: folder.appendingPathComponent(viewport.screenshotName)) }
        for (viewport, data) in output.thumbnails { try data.write(to: folder.appendingPathComponent(viewport.thumbnailName)) }
        let record = CaptureRecord(id: manifest.id, folder: manifest.id, url: manifest.url, title: manifest.title,
            capturedAt: manifest.capturedAt, status: manifest.status, views: CaptureViewport.allCases.filter { manifest.views[$0.rawValue] != nil }, mode: manifest.mode)
        lock.withLock { entries.insert(.init(location: location, record: record, manifest: manifest, folder: folder), at: 0) }
        return record
    }

    func list(_ location: CaptureLocation) throws -> [CaptureRecord] { lock.withLock { entries.filter { $0.location == location }.map(\.record) } }
    func folderURL(for record: CaptureRecord, in location: CaptureLocation) throws -> URL { try entry(record, location).folder }
    func manifest(for record: CaptureRecord, in location: CaptureLocation) throws -> CaptureManifest { try entry(record, location).manifest }
    func trash(_ record: CaptureRecord, in location: CaptureLocation) throws {
        lock.withLock { entries.removeAll { $0.location == location && $0.record.id == record.id } }
    }
    private func entry(_ record: CaptureRecord, _ location: CaptureLocation) throws -> Entry {
        try lock.withLock {
            guard let entry = entries.first(where: { $0.location == location && $0.record.id == record.id }) else {
                throw CaptureError.io("找不到示意抓取记录。")
            }
            return entry
        }
    }
}

struct CapturePreviewWriter: FigmaBundleWriting {
    func writeBundle(captureFolder: URL, to destination: URL) throws {
        throw CaptureError.io("示意数据不能导出真实图层包。")
    }
}

#Preview("网页抓取 · 示意数据") {
    let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        .appendingPathComponent(".build/cp6-tmp/preview")
    let services = CaptureServices(engine: CapturePreviewEngine(), store: CapturePreviewStore(root: root), bundleWriter: CapturePreviewWriter(), isPreview: true,
        saveAsset: { _, _ in throw CaptureError.io("示意数据不能存入实际素材库。") })
    CaptureWorkspace(projectID: nil, library: ProjectLibrary(locations: nil), services: services, dataRoot: root)
        .frame(width: Labs.contentMaxWidth, height: Labs.sheetHeight)
}
#endif
