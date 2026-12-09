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
        var assetSaveContext: CanvasAssetSaveContext? = nil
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
                if pageCount > 1 {
                    Text("\(index - firstPage + 1) / \(pageCount)").font(Labs.caption).foregroundStyle(Labs.muted)
                }
                if let label = selection.label { LabsBadge(text: label, tone: label == "模拟" ? .warning : .success) }
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            // 翻页箭头放在图片两侧；有对照图（M2 精修前）时不翻到对照图，改为按住对比。
            CanvasBodyThumbnail(picture: comparing ? selection.images[0] : selection.images[index], history: history,
                                height: Labs.settingsHeight - 2 * Labs.toolbarHeight, width: Labs.sheetWidth - 2 * Labs.pagePadding)
                .overlay(alignment: .topLeading) {
                    if comparing {
                        LabsBadge(text: selection.images[0].title, tone: .neutral).padding(Labs.radiusS)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hasBefore {
                        // 修图软件式对比：按住显示原图，松开回到精修结果。
                        Image(systemName: "square.split.2x1")
                            .font(Labs.title)
                            .foregroundStyle(comparing ? Labs.link : Labs.ink)
                            .frame(width: Labs.controlHeight + Labs.radiusS, height: Labs.controlHeight + Labs.radiusS)
                            .background(comparing ? Labs.accentSoft : Labs.paper, in: Circle())
                            .overlay(Circle().stroke(Labs.hairline, lineWidth: Labs.hairlineWidth))
                            .contentShape(Circle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { _ in if !comparing { comparing = true } }
                                .onEnded { _ in comparing = false })
                            .padding(Labs.radiusS)
                            .help("按住对比原图")
                            .accessibilityLabel("按住对比原图")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .overlay {
                    if pageCount > 1 {
                        HStack {
                            pageArrow("chevron.left", label: "上一张") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                            Spacer()
                            pageArrow("chevron.right", label: "下一张") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                        }.padding(Labs.radiusS)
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
                    if let context = selection.assetSaveContext {
                        let title = candidate.flatMap { context.titles.indices.contains($0) ? context.titles[$0] : nil }
                        context.button(history: history, runID: export.id, filename: export.filename, title: title) { notice = $0 }
                    }
                }
                if let notice { Text(notice).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(2).help(notice) }
            }
            if let plan = selection.plan {
                ScrollView { Text(plan).font(Labs.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: Labs.coverHeight)
            }
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
    }

    @State private var comparing = false
    /// 对照图（offset 之前的图片）不参与翻页。
    private var hasBefore: Bool { selection.offset > 0 && selection.images.count > selection.offset }
    private var firstPage: Int { hasBefore ? selection.offset : 0 }
    private var pageCount: Int { selection.images.count - firstPage }

    private func step(_ delta: Int) {
        guard pageCount > 0 else { return }
        index = firstPage + ((index - firstPage + delta) % pageCount + pageCount) % pageCount
    }

    private func pageArrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Labs.title)
                .frame(width: Labs.controlHeight + Labs.radiusS, height: Labs.controlHeight + Labs.radiusS)
                .background(Labs.paper, in: Circle())
                .overlay(Circle().stroke(Labs.hairline, lineWidth: Labs.hairlineWidth))
        }
        .buttonStyle(LabsPlainPressStyle()).help(label).accessibilityLabel(label)
    }
}
