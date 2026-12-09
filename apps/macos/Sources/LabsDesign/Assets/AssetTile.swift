import LabsProjectStore
import SwiftUI

struct AssetTile: View {
    let record: AssetRecord
    let collection: AssetCollection
    let revision: Int
    let selected: Bool
    let atLimit: Bool
    let toggle: () -> Void
    @State private var image: CGImage?
    @State private var missing = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Labs.radiusM)
        let pixels = Int((Labs.coverHeight * scale).rounded(.up))
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: Labs.radiusS) {
                Group {
                    if let image { Image(decorative: image, scale: scale).resizable().scaledToFit() }
                    else if missing { Text("素材文件不可用").font(Labs.caption).foregroundStyle(Labs.error) }
                    else { ProgressView().controlSize(.small) }
                }
                .frame(maxWidth: .infinity).frame(height: Labs.coverHeight / 2)
                .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(Labs.nodeCandidateCheck).foregroundStyle(Labs.link)
                            .background(Labs.paper, in: Circle()).padding(Labs.radiusS)
                    }
                }
                Text(record.name).font(Labs.bodyMedium).lineLimit(2, reservesSpace: true)
                HStack(spacing: Labs.radiusXS) {
                    Text(Self.sourceLabel(record.origin)).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
                    Spacer(minLength: 0)
                    if record.mock { LabsBadge(text: "模拟", tone: .warning) }
                }.frame(height: Labs.rowHeight)
            }
            .padding(Labs.radiusM).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Labs.accentSoft : Labs.subtle, in: shape)
            .overlay(shape.strokeBorder(selected ? Labs.link : Labs.hairline,
                                        lineWidth: selected ? Labs.nodeCandidateSelectedStroke : Labs.hairlineWidth))
            .contentShape(shape)
        }
        .buttonStyle(LabsPlainPressStyle())
        .disabled(atLimit || (image == nil && !selected))
        .accessibilityLabel([record.name, Self.sourceLabel(record.origin), record.mock ? "模拟" : nil,
                             missing ? "素材文件不可用" : nil].compactMap { $0 }.joined(separator: "，"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: LoadKey(record: record, revision: revision, pixels: pixels)) {
            image = nil; missing = false
            let loaded = await AssetThumbnailLoader.shared.image(record, in: collection, pixels: pixels)
            guard !Task.isCancelled else { return }
            image = loaded; missing = loaded == nil
        }
    }

    private struct LoadKey: Equatable { let record: AssetRecord; let revision: Int; let pixels: Int }

    private static func sourceLabel(_ origin: AssetOrigin) -> String {
        switch origin {
        case .canvasRun(_, let workflow, _, _): return workflow.isEmpty ? "运行产出" : "运行 · \(workflow)"
        case .upload: return "上传"
        case .capture: return "网页抓取"
        case .website: return "网站产出"
        case .reference(let projectID, let projectName, _):
            return "引用自 \(projectName ?? projectID ?? "公共素材库")"
        case .legacyImport: return "迁入"
        }
    }
}

/// 在后台串行降采样，避免滚动时同时读取多张原图。
private actor AssetThumbnailLoader {
    static let shared = AssetThumbnailLoader()

    func image(_ record: AssetRecord, in collection: AssetCollection, pixels: Int) -> CGImage? {
        guard !Task.isCancelled, let data = try? AssetPickerImage.bytes(record, in: collection) else { return nil }
        return CanvasBodyRaster.thumbnail(data, pixels: pixels)
    }
}
