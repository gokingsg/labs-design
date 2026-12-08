import AppKit
import ImageIO
import SwiftUI

struct CanvasBodyAssetButton: View {
    let model: CanvasPageModel
    let id: String
    var title = "从项目素材选择"
    @State private var presenting = false

    var body: some View {
        LabsButton(title: title, symbol: "folder", kind: .quiet) { presenting = true }
            .disabled(model.runs.isRunning)
            .sheet(isPresented: $presenting) { CanvasBodyAssetPicker(model: model, id: id) }
    }
}

struct CanvasBodyAssetPicker: View {
    @ObservedObject var model: CanvasPageModel
    let id: String
    var source: CanvasProjectAssets = .live
    var initialListing: CanvasProjectAssets.Listing? = nil
    @State private var listing: CanvasProjectAssets.Listing?
    @State private var reading = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            HStack {
                Text("从项目素材选择").font(Labs.title)
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let problem { Text(problem).font(Labs.caption).foregroundStyle(Labs.error) }
            switch listing ?? initialListing {
            case nil: ProgressView("正在读取项目素材…").controlSize(.small)
            case .unavailable: message("项目素材不可用：未找到可读取的工作区。")
            case .noProject: message("请先在画布工具栏选择一个项目。")
            case .available(let assets) where assets.isEmpty:
                message("当前项目还没有素材。可在项目素材导入图片，或在任务结果中采用输出。")
            case .available(let assets):
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.coverHeight), spacing: Labs.radiusM)], spacing: Labs.radiusM) {
                        ForEach(assets) { asset in
                            Button { choose(asset) } label: {
                                VStack(alignment: .leading, spacing: Labs.radiusS) {
                                    CanvasBodyAssetThumbnail(asset: asset)
                                    Text(asset.name).font(Labs.body).lineLimit(2)
                                    if asset.isSample { LabsBadge(text: "示例", tone: .warning) }
                                }.padding(Labs.radiusM)
                            }.buttonStyle(LabsPlainPressStyle()).disabled(reading)
                        }
                    }
                }.frame(maxHeight: Labs.settingsHeight - Labs.toolbarHeight)
            }
        }
        .padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
        .task(id: model.projectID) {
            guard initialListing == nil else { return }
            listing = nil
            let project = model.projectID, source = source
            let sample = model.projects.first { $0.id == project }?.isSample == true
            let next = await Task.detached(priority: .utility) { source.list(projectID: project, sample: sample) }.value
            if !Task.isCancelled { listing = next }
        }
    }

    private func message(_ text: String) -> some View { Text(text).font(Labs.body).foregroundStyle(Labs.muted) }

    private func choose(_ asset: CanvasProjectAssets.Asset) {
        guard asset.projectID == model.projectID else { problem = "当前项目已切换。"; return }
        let session = model.session
        reading = true; problem = nil
        Task {
            defer { reading = false }
            do {
                let url = try await Task.detached(priority: .utility) { try asset.dataURL() }.value
                guard model.session === session else { throw CanvasFileError("当前项目已切换。") }
                try Self.apply(url, to: id, model: model)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }

    @MainActor static func apply(_ dataURL: String, to id: String, model: CanvasPageModel) throws {
        guard !model.runs.isRunning,
              let node = model.document.nodes.first(where: { $0.id == id }), node.data.defId == "io.image", !node.data.bypass else {
            throw CanvasFileError("图片节点当前不可编辑。")
        }
        var images = node.data.params["images"]?.arrayValue ?? []
        if node.data.params["images"] == nil,
           let legacy = node.data.params["value"]?.stringValue ?? node.data.params["value"]?["url"]?.stringValue,
           legacy.hasPrefix("data:image/") { images = [.string(legacy)] }
        guard images.count < 6 else { throw CanvasFileError("图片节点最多使用 6 张图，请先移除一张。") }
        model.updateParams(id, patch: ["images": .array(images + [.string(dataURL)]), "value": .null])
    }
}

private struct CanvasBodyAssetThumbnail: View {
    let asset: CanvasProjectAssets.Asset
    @State private var image: CGImage?
    @State private var missing = false

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else if missing { Text("素材文件不可用").font(Labs.caption).foregroundStyle(Labs.error) }
            else { ProgressView().controlSize(.small) }
        }.frame(height: Labs.coverHeight / 2).frame(maxWidth: .infinity)
            .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
            .task(id: asset.id) {
                let asset = asset
                let pixels = Int(Labs.coverHeight * 2)
                let result = await Task.detached(priority: .utility) {
                    guard let bytes = try? asset.imageData() else { return nil as CGImage? }
                    return CanvasBodyRaster.thumbnail(bytes, pixels: pixels)
                }.value
                guard !Task.isCancelled else { return }
                image = result; missing = result == nil
            }
    }
}

enum CanvasBodyRaster {
    static func thumbnail(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ] as CFDictionary)
    }
}
