import AppKit
import ImageIO
import LabsGraphCore
import LabsProjectStore
import SwiftUI

struct CanvasBodyAssetButton: View {
    let model: CanvasPageModel
    let id: String
    var title = "从项目素材选择"
    @State private var presenting = false

    var body: some View {
        let unavailable = model.library?.isAvailable != true
        LabsButton(title: title, symbol: "folder", kind: .quiet) { presenting = true }
            .disabled(model.runs.isRunning || unavailable)
            .help(unavailable ? "项目存储不可用" : "从项目或公共素材库选择参考图")
            .sheet(isPresented: $presenting) { CanvasBodyAssetPicker(model: model, id: id).id(model.projectID) }
    }
}

struct CanvasBodyAssetPicker: View {
    @ObservedObject var model: CanvasPageModel
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let library = model.library {
            let session = model.session
            let params = model.document.nodes.first { $0.id == id }?.data.params ?? [:]
            AssetPickerSheet(library: library, projectID: model.projectID, existingCount: Self.images(in: params).count,
                             initialTab: model.projectID == nil ? .library : .current) { references in
                try await Self.apply(references, to: id, model: model, session: session)
            }
        } else {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                Text("项目存储不可用").font(Labs.body)
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
        }
    }

    @MainActor static func apply(_ references: [AssetReference], to id: String, model: CanvasPageModel, session: CanvasProjectSession) async throws {
        guard model.session === session else { throw CanvasFileError("当前项目已切换。") }
        guard let library = model.library else { throw ProjectLibrary.unavailable }
        let images = try editableImages(to: id, model: model)
        let picks = try await AssetPickerFlow.materialize(references, into: model.projectID, existingCount: images.count, library: library)
        // 保留现有图片校验，但不把字节编码进画布。
        let values = try await Task.detached(priority: .userInitiated) {
            try picks.map { pick in
                _ = try AssetPickerImage.bytes(pick.record, in: pick.collection)
                return pick.reference.string
            }
        }.value
        guard model.session === session else { throw CanvasFileError("当前项目已切换。") }
        try apply(values, to: id, model: model)
    }

    @MainActor static func apply(_ dataURL: String, to id: String, model: CanvasPageModel) throws {
        try apply([dataURL], to: id, model: model)
    }

    @MainActor static func apply(_ values: [String], to id: String, model: CanvasPageModel) throws {
        let images = try editableImages(to: id, model: model)
        guard values.count <= AssetPickerFlow.remaining(images.count) else {
            throw CanvasFileError("图片节点最多使用 6 张图，请先移除一张。")
        }
        guard !values.isEmpty else { return }
        model.updateParams(id, patch: ["images": .array(images + values.map(JSONValue.string)), "value": .null])
    }

    @MainActor private static func editableImages(to id: String, model: CanvasPageModel) throws -> [JSONValue] {
        guard !model.runs.isRunning,
              let node = model.document.nodes.first(where: { $0.id == id }), node.data.defId == "io.image", !node.data.bypass else {
            throw CanvasFileError("图片节点当前不可编辑。")
        }
        return images(in: node.data.params)
    }

    private static func images(in params: [String: JSONValue]) -> [JSONValue] {
        if let images = params["images"] { return images.arrayValue ?? [] }
        if let legacy = params["value"]?.stringValue ?? params["value"]?["url"]?.stringValue,
           legacy.hasPrefix("data:image/") { return [.string(legacy)] }
        return []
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
