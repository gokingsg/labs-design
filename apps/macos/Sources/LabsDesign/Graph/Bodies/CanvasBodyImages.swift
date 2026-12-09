import AppKit
import ImageIO
import LabsGraphCore
import LabsGraphRunner
import os
import SwiftUI
import UniformTypeIdentifiers

struct CanvasBodyPicture: Equatable {
    enum Source: Equatable { case reference(String), bundled(String) }
    let source: Source
    let title: String

    init(_ url: String, title: String) { self.source = .reference(url); self.title = title }
    init(bundlePath: String, title: String) { self.source = .bundled(bundlePath); self.title = title }

    init?(value: JSONValue, title: String) {
        if let path = value["path"]?.stringValue, let url = value["url"]?.stringValue {
            if url.hasPrefix("/api/styles/assets/") { self.init(bundlePath: "styles/" + path, title: title); return }
            if url.hasPrefix("/api/illustrations/assets/") { self.init(bundlePath: "illustrations/" + path, title: title); return }
        }
        if let url = value["url"]?.stringValue ?? value["dataUrl"]?.stringValue ?? value.stringValue {
            self.init(url, title: title)
        } else if let id = value["historyId"]?.stringValue, let file = value["file"]?.stringValue {
            self.init("/api/history/\(id)/\(file)", title: title)
        } else { return nil }
    }
}

/// 单一后台解码通道，缓存仅保留按路径和尺寸降采样的文件图。
actor CanvasBodyImageLoader {
    static let shared = CanvasBodyImageLoader()
    private static let resolver = OSAllocatedUnfairLock<(@Sendable (String) throws -> URL)?>(initialState: nil)

    static func setAssetResolver(_ resolve: (@Sendable (String) throws -> URL)?) {
        resolver.withLock { $0 = resolve }
    }

    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    func image(_ source: CanvasBodyPicture.Source, history: URL, pixels: Int) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let file: URL?
        let inline: String?
        switch source {
        case .bundled(let path): file = try? RunnerResources.url(path); inline = nil
        case .reference(let value) where value.hasPrefix("asset:"):
            let resolve = Self.resolver.withLock { $0 }
            file = try? resolve?(value)
            inline = nil
        case .reference(let value):
            file = Self.historyFile(value, history: history)
            inline = value.hasPrefix("data:image/") ? value : nil
        }
        let key = file.map { "\($0.path):\(pixels)" as NSString }
        if let key, let image = cache.object(forKey: key) { return image }
        let input: CGImageSource?
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        if let file { input = CGImageSourceCreateWithURL(file as CFURL, options) }
        else if let inline, let comma = inline.firstIndex(of: ","),
                let data = Data(base64Encoded: String(inline[inline.index(after: comma)...])) {
            input = CGImageSourceCreateWithData(data as CFData, options)
        } else { return nil }
        guard let input, !Task.isCancelled,
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        if let key { cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
        return image
    }

    nonisolated static func historyFile(_ value: String, history: URL) -> URL? {
        guard value.hasPrefix("/api/history/"),
              let path = value.dropFirst("/api/history/".count).split(separator: "?", omittingEmptySubsequences: false).first,
              path.split(separator: "/", omittingEmptySubsequences: false).count == 2,
              let file = CanvasRunResult.localFile(for: value, history: history) else { return nil }
        let resolved = file.resolvingSymlinksInPath().standardizedFileURL
        let root = history.resolvingSymlinksInPath().standardizedFileURL
        return resolved.path.hasPrefix(root.path + "/") ? resolved : nil
    }
}

struct CanvasBodyThumbnail: View {
    let picture: CanvasBodyPicture
    let history: URL
    let height: CGFloat
    var width: CGFloat? = nil
    @Environment(\.displayScale) private var displayScale
    @State private var loaded: CGImage?
    @State private var unavailable = false

    var body: some View {
        let pixels = Int((max(width ?? height, height) * displayScale).rounded(.up))
        GeometryReader { geometry in
            Group {
                if let loaded {
                    Image(decorative: loaded, scale: displayScale).resizable().scaledToFit()
                } else {
                    Image(systemName: unavailable ? "photo.badge.exclamationmark" : "photo")
                        .font(Labs.body).foregroundStyle(Labs.muted)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(width: width, height: height)
        .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .accessibilityLabel(unavailable ? "\(picture.title)，没有本机预览" : picture.title)
        .task(id: LoadKey(source: picture.source, pixels: pixels)) {
            loaded = nil; unavailable = false
            let image = await CanvasBodyImageLoader.shared.image(picture.source, history: history, pixels: pixels)
            guard !Task.isCancelled else { return }
            loaded = image; unavailable = image == nil
        }
    }

    private struct LoadKey: Equatable { let source: CanvasBodyPicture.Source; let pixels: Int }
}

struct CanvasBodyImageInput: View {
    let model: CanvasPageModel
    let id: String
    let key: String
    let title: String
    var maxCount = 1
    var clearLegacy = false
    var allowed: [UTType] = [.image]
    var wired: [CanvasBodyPicture] = []
    var replaceConnection = false
    var nodeFooter = false
    var measuring = false
    @State private var target = false
    @State private var loading = false

    private var params: [String: JSONValue] { model.document.nodes.first { $0.id == id }?.data.params ?? [:] }
    private var images: [String] {
        if let values = params[key]?.arrayValue { return values.compactMap(\.stringValue) }
        let value = clearLegacy ? params["value"] : params[key]
        if let url = value?.stringValue ?? value?["url"]?.stringValue, url.hasPrefix("data:") { return [url] }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: nodeFooter ? Labs.nodeFooterGap : Labs.radiusXS) {
            if nodeFooter {
                if measuring { preview }
                else { ScrollView { preview } }
                HStack(spacing: Labs.radiusXS) {
                    addButton
                    Spacer(minLength: 0)
                    CanvasBodyAssetButton(model: model, id: id, title: "项目素材")
                }
            } else {
                addButton
                items
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(target ? Labs.accentSoft : nodeFooter ? Labs.clear : Labs.wash,
                    in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !loading, !files.isEmpty, maxCount == 1 || images.count < maxCount else { return false }
            load(files)
            return true
        } isTargeted: { target = $0 }
    }

    private var addButton: some View {
        LabsButton(title: buttonTitle, symbol: "photo.badge.plus", kind: .quiet, action: choose)
            .disabled(loading || (maxCount > 1 && images.count >= maxCount))
    }

    private var preview: some View {
        Group {
            if wired.isEmpty && images.isEmpty {
                VStack(spacing: Labs.radiusS) {
                    Image(systemName: "photo").font(Labs.title)
                    Text("将图片拖到这里，或在下方添加。").font(Labs.caption).multilineTextAlignment(.center)
                }.foregroundStyle(Labs.muted)
            } else { items }
        }
        .padding(Labs.radiusM)
        .frame(maxWidth: .infinity, minHeight: Labs.nodePreviewMinimumHeight)
        .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusXS))
    }

    @ViewBuilder private var items: some View {
        let history = model.runs.environment.historyDirectory
        if !wired.isEmpty || !images.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.listRowHeight), spacing: Labs.radiusXS)], spacing: Labs.radiusXS) {
                ForEach(wired.indices, id: \.self) { index in
                    CanvasBodyThumbnail(picture: wired[index], history: history, height: Labs.listRowHeight)
                }
                ForEach(images.indices, id: \.self) { index in
                    VStack(spacing: 0) {
                        if allowed != [.item] {
                            CanvasBodyThumbnail(picture: .init(images[index], title: "参考图 \(index + 1)"), history: history, height: Labs.listRowHeight)
                        } else {
                            Text(params["fileName"]?.stringValue ?? "文件已选择").font(Labs.caption).lineLimit(1)
                        }
                        LabsButton(title: "移除", kind: .quiet) { remove(index) }
                            .accessibilityLabel("移除第 \(index + 1) 项")
                    }
                }
            }
        }
    }

    private var buttonTitle: String {
        if loading { return "正在读取…" }
        if maxCount > 1 { return images.isEmpty ? title : "添加更多（\(images.count)/\(maxCount)）" }
        return title
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = allowed
        panel.allowsMultipleSelection = maxCount > 1
        panel.canChooseDirectories = false
        panel.prompt = "选用"
        panel.begin { response in if response == .OK { load(panel.urls) } }
    }

    private func load(_ urls: [URL]) {
        let types = allowed
        let room = maxCount > 1 ? max(0, maxCount - images.count) : 1
        guard room > 0, !loading else { return }
        loading = true
        Task { @MainActor in
            let files = await Task.detached(priority: .utility) {
                filesToDataURLs(urls, types: types, count: room)
            }.value
            loading = false
            guard let first = files.first else { model.showNotice("未能读取所选文件，请检查文件格式。"); return }
            if maxCount > 1 { write(Array((images + files.map(\.dataURL)).prefix(maxCount))) }
            else {
                let value = JSONValue.string(first.dataURL)
                if replaceConnection { model.setBodyImageSource(id, port: key, value: value) }
                else {
                    var patch: [String: JSONValue] = [key: value]
                    if key == "value" { patch["fileName"] = .string(first.name) }
                    model.updateParams(id, patch: patch)
                }
            }
        }
    }

    private func remove(_ index: Int) {
        var current = images
        guard current.indices.contains(index) else { return }
        current.remove(at: index)
        if maxCount > 1 { write(current) }
        else { model.updateParams(id, patch: key == "value" ? [key: .null, "fileName": .null] : [key: .null]) }
    }

    private func write(_ values: [String]) {
        var patch: [String: JSONValue] = [key: .array(values.map(JSONValue.string))]
        if clearLegacy { patch["value"] = .null }
        model.updateParams(id, patch: patch)
    }
}

private func filesToDataURLs(_ urls: [URL], types: [UTType], count: Int) -> [(dataURL: String, name: String)] {
    var result: [(String, String)] = []
    for url in urls where url.isFileURL && result.count < count {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
        let type: UTType
        if types == [.item] { type = UTType(filenameExtension: url.pathExtension) ?? .data }
        else {
            guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let raw = CGImageSourceGetType(source), let imageType = UTType(raw as String),
                  types.contains(where: { imageType.conforms(to: $0) }) else { continue }
            type = imageType
        }
        result.append(("data:\(type.preferredMIMEType ?? "application/octet-stream");base64,\(data.base64EncodedString())", url.lastPathComponent))
    }
    return result
}
