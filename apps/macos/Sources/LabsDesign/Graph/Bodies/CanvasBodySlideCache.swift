import AppKit
import CryptoKit
import ImageIO
import LabsGraphRunner
import SwiftUI
import UniformTypeIdentifiers

/// File references from archives are data, not navigation URLs. Never follow an archive's symbolic links.
enum CanvasBodyArchiveFile {
    static func directory(_ id: String, history: URL) -> URL? {
        guard id.range(of: #"\A[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil else { return nil }
        let root = history.resolvingSymlinksInPath().standardizedFileURL
        let dir = root.appendingPathComponent(id, isDirectory: true)
        guard (try? dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])).map({ $0.isDirectory == true && $0.isSymbolicLink != true }) == true else { return nil }
        return dir
    }

    static func file(_ name: String, id: String, history: URL) -> URL? {
        guard name.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil,
              let folder = directory(id, history: history), HistoryArchive.locate(historyId: id, file: name, in: history) != nil else { return nil }
        let file = folder.appendingPathComponent(name)
        let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return info?.isRegularFile == true && info?.isSymbolicLink != true ? file : nil
    }

    static func parts(_ reference: String?) -> (id: String, name: String)? {
        guard let reference, reference.hasPrefix("/api/history/") else { return nil }
        let bits = reference.dropFirst("/api/history/".count).split(separator: "/", omittingEmptySubsequences: false)
        guard bits.count == 2, let id = bits[0].removingPercentEncoding,
              let file = bits[1].removingPercentEncoding else { return nil }
        return (id, file)
    }

    static func reference(_ reference: String?, history: URL) -> URL? {
        guard let parts = parts(reference) else { return nil }
        return file(parts.name, id: parts.id, history: history)
    }
}

struct CanvasBodyExport: Sendable {
    enum Kind { case image, deck }
    let history: URL
    let id: String
    let name: String

    init(history: URL, id: String, filename: String, kind: Kind) throws {
        let extensions = ["png", "jpg", "jpeg", "webp", "gif", "tiff", "heic", "avif"]
        guard (kind == .deck ? filename == "deck.html" : extensions.contains((filename as NSString).pathExtension.lowercased())),
              CanvasBodyArchiveFile.file(filename, id: id, history: history) != nil else {
            throw CanvasFileError("存档中没有可导出的文件。")
        }
        self.history = history; self.id = id; self.name = filename
    }

    func copy(to destination: URL) throws {
        guard destination.isFileURL,
              let file = CanvasBodyArchiveFile.file(name, id: id, history: history),
              file.resolvingSymlinksInPath().standardizedFileURL != destination.resolvingSymlinksInPath().standardizedFileURL else {
            throw CanvasFileError("源文件已不可用，或导出目标与源文件相同。")
        }
        try Data(contentsOf: file).write(to: destination, options: .atomic)
    }

    @MainActor func choose(report: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [UTType(filenameExtension: (name as NSString).pathExtension) ?? .data]
        panel.prompt = "导出"
        if name == "deck.html" {
            panel.message = "导出静态 HTML，不是可编辑 PPTX。应用不会打开生成的 HTML。"
        }
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            Task { @MainActor in
                do {
                    try await Task.detached(priority: .utility) { try copy(to: destination) }.value
                    report("已导出：\(destination.lastPathComponent)")
                } catch { report("导出失败：\(error.localizedDescription)") }
            }
        }
    }
}

@MainActor
final class CanvasBodySlideCache {
    static let shared = CanvasBodySlideCache()
    private var queue: Task<Void, Never>?
    private var pending: [URL: Task<URL, Error>] = [:]
    private let renderer: PresentationWebRenderer
    nonisolated static let width = 960
    nonisolated static let height = 540

    init(ruleStoreDirectory: URL? = nil) { renderer = PresentationWebRenderer(ruleStoreDirectory: ruleStoreDirectory) }

    func snapshot(_ reference: String, history: URL) async throws -> URL {
        guard let parts = CanvasBodyArchiveFile.parts(reference), parts.name.hasSuffix(".html") else {
            throw CanvasFileError("该页没有本机 HTML 存档。")
        }
        try Task.checkCancellation()
        let sourceKey = history.standardizedFileURL.appendingPathComponent(parts.id).appendingPathComponent(parts.name)
        if let existing = pending[sourceKey] { return try await existing.value }
        let previous = queue
        let task = Task {
            await previous?.value
            defer { self.pending.removeValue(forKey: sourceKey) }
            let input = try await Task.detached(priority: .utility) { () throws -> (url: URL, html: String?) in
                guard let source = CanvasBodyArchiveFile.file(parts.name, id: parts.id, history: history),
                      let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 32 * 1024 * 1024 else {
                    throw CanvasFileError("页面存档缺失或超出预览大小限制。")
                }
                let data = try Data(contentsOf: source)
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                let filename = "pc07b-preview-\(hash).png"
                let target = source.deletingLastPathComponent().appendingPathComponent(filename)
                if CanvasBodyArchiveFile.file(filename, id: parts.id, history: history).map(Self.validPNG) == true {
                    return (target, nil)
                }
                guard let html = String(data: data, encoding: .utf8) else { throw CanvasFileError("页面存档不是 UTF-8 HTML。") }
                return (target, html)
            }.value
            let url = input.url
            guard let html = input.html else { return url }
            let png = try await self.renderer.snapshot(html: html, width: Self.width, height: Self.height)
            try await Task.detached(priority: .utility) {
                guard let folder = CanvasBodyArchiveFile.directory(parts.id, history: history), folder.path == url.deletingLastPathComponent().path,
                      (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil else {
                    throw CanvasFileError("不能写入该次运行的预览缓存。")
                }
                try png.write(to: url, options: .atomic)
            }.value
            return url
        }
        pending[sourceKey] = task
        queue = Task { _ = await task.result }
        return try await task.value
    }

    private nonisolated static func validPNG(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else { return false }
        return info[kCGImagePropertyPixelWidth as String] as? Int == width && info[kCGImagePropertyPixelHeight as String] as? Int == height
    }
}

private struct CanvasBodySlideCacheKey: EnvironmentKey {
    static let defaultValue: CanvasBodySlideCache? = nil
}

extension EnvironmentValues {
    var canvasBodySlideCache: CanvasBodySlideCache? {
        get { self[CanvasBodySlideCacheKey.self] }
        set { self[CanvasBodySlideCacheKey.self] = newValue }
    }
}

struct CanvasBodySlideImage: View {
    let reference: String?
    let title: String
    let history: URL
    let height: CGFloat
    var measuring = false
    var cache: CanvasBodySlideCache? = nil
    @Environment(\.canvasBodySlideCache) private var injectedCache
    @State private var image: CGImage?
    @State private var problem: String?
    private struct Key: Equatable { let reference: String?; let history: URL; let height: CGFloat }

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else if let problem {
                Image(systemName: "photo.badge.exclamationmark").font(Labs.body).help(problem)
                    .accessibilityLabel("\(title)：\(problem)")
            } else if measuring { Image(systemName: "photo").font(Labs.body) }
            else { ProgressView().controlSize(.small).accessibilityLabel("正在渲染\(title)") }
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .foregroundStyle(Labs.muted).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .task(id: Key(reference: reference, history: history, height: height)) {
            guard !measuring else { return }
            image = nil; problem = nil
            guard let reference else { problem = "页面存档缺失"; return }
            guard let renderer = cache ?? injectedCache ?? (CanvasDataDirectory.isTesting ? nil : .shared) else {
                problem = "未配置预览渲染目录"; return
            }
            do {
                let file = try await renderer.snapshot(reference, history: history)
                let pixels = min(CanvasBodySlideCache.width, Int(height * 3))
                let raster = await Task.detached(priority: .utility) {
                    (try? Data(contentsOf: file)).flatMap { CanvasBodyRaster.thumbnail($0, pixels: pixels) }
                }.value
                guard !Task.isCancelled else { return }
                image = raster
                if raster == nil { problem = "无法读取 PNG 快照" }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}
