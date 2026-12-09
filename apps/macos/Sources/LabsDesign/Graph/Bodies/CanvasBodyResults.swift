import LabsGraphCore
import SwiftUI

struct CanvasBodyResult {
    let value: JSONValue?
    init(_ value: JSONValue?) { self.value = value }

    static func badge(_ output: NodeOutput) -> String? {
        if output.mock { return "模拟" }
        return output.result != nil && [.done, .review].contains(output.status) ? "真实结果" : nil
    }

    var candidates: [CanvasBodyPicture] {
        let titles = value?["titles"]?.arrayValue ?? []
        let values = value?["candidates"]?.arrayValue ?? []
        // 保留数组索引，缺图不能导致选用后实际选中另一张。
        return values.enumerated().map { index, candidate in
            let role = candidate["role"]?.stringValue
            let roleTitle = role == "foreground" ? "前景图" : (role == "background" ? "背景图" : nil)
            let title = roleTitle ?? (titles.indices.contains(index) ? titles[index].stringValue : nil)
                ?? candidate["title"]?.stringValue ?? "候选 \(index + 1)"
            return CanvasBodyPicture(value: candidate, title: title) ?? CanvasBodyPicture("", title: title)
        }
    }

    var images: [CanvasBodyPicture] {
        guard let value else { return [] }
        let assets = value["illustrationAssets"]?.arrayValue ?? value["assets"]?.arrayValue
        let values = assets ?? value.arrayValue ?? [value]
        return values.enumerated().flatMap { index, item -> [CanvasBodyPicture] in
            if let members = item["members"]?.arrayValue, item["kind"] == "pose-composite" {
                return members.compactMap { member in
                    guard let path = member["path"]?.stringValue else { return nil }
                    return CanvasBodyPicture(bundlePath: "illustrations/" + path, title: member["name"]?.stringValue ?? "参考姿态")
                }
            }
            if let string = item.stringValue, !string.hasPrefix("data:image/"), !string.hasPrefix("/api/history/") { return [] }
            let title = item["name"]?.stringValue ?? item["title"]?.stringValue ?? "参考图 \(index + 1)"
            return CanvasBodyPicture(value: item, title: title).map { [$0] } ?? []
        }
    }

    var text: String? {
        let string = value?.stringValue ?? value?["text"]?.stringValue ?? value?["prompt"]?.stringValue
            ?? value?["plan"]?.stringValue ?? value?["reason"]?.stringValue ?? value?["summary"]?.stringValue
        guard let string, !string.isEmpty, !string.hasPrefix("data:"), !string.hasPrefix("/api/history/") else { return nil }
        return string
    }

    var colors: [JSONValue] { value?["colors"]?.arrayValue ?? [] }
}

struct CanvasBodySwatches: View {
    let colors: [JSONValue]
    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            ForEach(colors.indices, id: \.self) { i in
                let color = colors[i]
                let hex = color["hex"]?.stringValue ?? ""
                HStack(spacing: Labs.radiusS) {
                    RoundedRectangle(cornerRadius: Labs.radiusXS).fill(Self.swatch(hex) ?? Labs.wash)
                        .frame(width: Labs.controlHeight, height: Labs.controlHeight)
                    Text(hex).font(Labs.body).textSelection(.enabled)
                    Text(color["role"] == "primary" ? "主色" : "辅助色").font(Labs.caption).foregroundStyle(Labs.muted)
                    if color["synthetic"]?.boolValue == true {
                        Text("建议色阶").font(Labs.micro).foregroundStyle(Labs.muted)
                    } else if let weight = color["weight"]?.doubleValue {
                        Text(weight.formatted(.percent.precision(.fractionLength(0)))).font(Labs.micro)
                    }
                }
            }
        }
    }

    // 产物数据，不是 UI 配色；无效值才回落到设计令牌。
    static func swatch(_ value: String) -> Color? {
        guard value.hasPrefix("#"), value.count == 7, let hex = UInt32(value.dropFirst(), radix: 16) else { return nil }
        return Color(.sRGB, red: Double((hex >> 16) & 255) / 255,
                     green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct CanvasBodyLightbox: View {
    struct Selection: Identifiable {
        let id = UUID()
        let images: [CanvasBodyPicture]
        let index: Int
        let label: String?
        let plan: String?
        /// 与 images 等长；有值的图片可从预览窗口导出原图。
        var exports: [Export?] = []
        /// images 前面插入的对照图（如精修前）数量；选用序号不含它们。
        var offset = 0
        var selected: Int? = nil
        /// 非空时预览窗口提供「选用此图」，写回节点的 selectedCand。
        var select: ((Int?) -> Void)? = nil
    }
    struct Export { let id: String; let filename: String }
    let selection: Selection
    let history: URL
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var chosen: Int?
    @State private var notice: String?

    init(selection: Selection, history: URL) {
        self.selection = selection; self.history = history
        _index = State(initialValue: selection.index); _chosen = State(initialValue: selection.selected)
    }

    private var candidate: Int? { index >= selection.offset ? index - selection.offset : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack {
                Text(selection.images[index].title).font(Labs.title).lineLimit(1)
                Text("\(index + 1) / \(selection.images.count)").font(Labs.caption).foregroundStyle(Labs.muted)
                if let label = selection.label { LabsBadge(text: label, tone: label == "模拟" ? .warning : .success) }
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            CanvasBodyThumbnail(picture: selection.images[index], history: history,
                                height: Labs.settingsHeight - 2 * Labs.toolbarHeight, width: Labs.sheetWidth - 2 * Labs.pagePadding)
            if selection.images.count > 1 {
                HStack {
                    LabsButton(title: "上一张", symbol: "chevron.left", kind: .quiet) { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    LabsButton(title: "下一张", symbol: "chevron.right", kind: .quiet) { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                }
            }
            HStack(spacing: Labs.radiusS) {
                if let select = selection.select, let candidate {
                    let isChosen = chosen == candidate
                    LabsButton(title: isChosen ? "取消选用" : "选用此图", symbol: isChosen ? "checkmark.circle.fill" : "circle",
                               kind: isChosen ? .quiet : .primary) {
                        chosen = isChosen ? nil : candidate
                        select(chosen)
                    }
                }
                if index < selection.exports.count, let export = selection.exports[index] {
                    CanvasBodyCandidateExport(history: history, id: export.id, filename: export.filename) { notice = $0 }
                }
                if let notice { Text(notice).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(2) }
            }
            if let plan = selection.plan {
                ScrollView { Text(plan).font(Labs.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: Labs.coverHeight)
            }
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
    }

    private func step(_ delta: Int) { index = (index + delta + selection.images.count) % selection.images.count }
}
