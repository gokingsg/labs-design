import LabsGraphCore
import LabsGraphRunner
import SwiftUI

/// 内置清单在线程外惰性读取，不访问网页端目录接口。
private actor CanvasBodyCatalogs {
    static let shared = CanvasBodyCatalogs()
    private var people: IllustrationManifest?
    private var elements: StyleManifest?

    func illustrations() throws -> IllustrationManifest {
        if let people { return people }
        let manifest = try RunnerCatalogs.illustrations()
        people = manifest
        return manifest
    }

    func styles() throws -> StyleManifest {
        if let elements { return elements }
        let manifest = try RunnerCatalogs.styles()
        elements = manifest
        return manifest
    }
}

/// 已读过的内置参考库，供新建的节点体（包括截快照用的）首帧就用上，不先显示一帧空的再变高。
@MainActor private enum CanvasBodyCatalogCache {
    static var styles: StyleManifest?
    static var people: IllustrationManifest?
}

struct CanvasBodyReferenceForm: View {
    let bodyModel: CanvasNodeBody
    @State private var styles: StyleManifest? = CanvasBodyCatalogCache.styles
    @State private var people: IllustrationManifest? = CanvasBodyCatalogCache.people
    @State private var category = ""
    @State private var query = ""
    @State private var failed = false

    private var params: [String: JSONValue] { bodyModel.params }
    private var isStyle: Bool { bodyModel.key == "io.style" }
    private var mode: String { params[isStyle ? "mode" : "selectionMode"]?.stringValue ?? (isStyle ? "auto" : "single") }
    private var selectionKey: String { isStyle ? "elementIds" : "characterIds" }
    private var selected: [String] { params[selectionKey]?.arrayValue?.compactMap(\.stringValue) ?? [] }
    private var styleLimit: Int { Int(max(1, min(6, params["limit"]?.doubleValue ?? 3))) }
    private var maximum: Int { isStyle ? styleLimit : mode == "random" ? Int.max : 6 }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            if isStyle { styleFields } else { personFields }
            if let brief = bodyModel.upstreamText("brief"), !brief.isEmpty { bodyModel.hint("已连接需求：\(brief)") }
            if failed { LabsHint(text: "未能读取内置参考库。") }
        }
        .task(id: isStyle) {
            do {
                if isStyle {
                    guard styles == nil else { return }
                    styles = try await CanvasBodyCatalogs.shared.styles()
                    CanvasBodyCatalogCache.styles = styles
                } else {
                    guard people == nil else { return }
                    people = try await CanvasBodyCatalogs.shared.illustrations()
                    CanvasBodyCatalogCache.people = people
                }
            } catch { failed = true }
        }
    }

    @ViewBuilder private var styleFields: some View {
        Text("Sea 插画").font(Labs.bodyMedium)
        bodyModel.hint("真实比例 · 纯色色块 · 平视构图")
        bodyModel.picker("mode", "元素参考", [("auto", "AI 按需求检索"), ("manual", "手动选取"), ("rules", "仅风格规范")], fallback: "auto")
        if mode != "rules" { bodyModel.picker("limit", "最多参考元素", counts(6), fallback: .number(3)) }
        bodyModel.editor("brief", "风格需求", placeholder: "说明场景或所需元素；也可以连入需求。", rows: 2, limit: 4000)
        if mode == "manual", let styles {
            Picker("元素分类", selection: $category) {
                Text("全部分类").tag("")
                ForEach(Set(styles.assets.map { $0["category"] }).sorted(), id: \.self) { Text($0) }
            }.font(Labs.body).controlSize(.small)
            LabsTextField(placeholder: "搜索英文元素名", text: $query)
            bodyModel.hint("已选 \(selected.count) / \(styleLimit)")
            choices(styles.filter(category: category, search: query.trimmingCharacters(in: .whitespacesAndNewlines)), pathKey: "path", prefix: "styles/")
        }
        bodyModel.hint("将风格接入 M1、M2 或终稿强化。")
    }

    @ViewBuilder private var personFields: some View {
        bodyModel.picker("selectionMode", "选人方式", [("single", "单选"), ("multiple", "多选"), ("random", "随机")], fallback: "single") { value in
            let next = value == "random" ? [] : value == "single" ? Array(selected.prefix(1)) : Array(selected.prefix(6))
            patch(["selectionMode": value, selectionKey: .array(next.map(JSONValue.string))])
        }
        if let people { choices(people.characters, pathKey: "avatarPath", prefix: "illustrations/") }
        if mode == "random" {
            bodyModel.picker("randomCount", "随机人数", counts(min(6, selected.isEmpty ? 6 : selected.count)), fallback: .number(1))
            bodyModel.hint(selected.isEmpty ? "未圈选时从全部人物抽取。" : "从已选人物中抽取。")
        } else { bodyModel.hint("已选 \(selected.count) 位 · 最多 6 位") }
        let reference = params["referenceMode"]?.stringValue ?? "sheet"
        bodyModel.picker("referenceMode", "参考方式", [("sheet", "人物模板（推荐）"), ("auto", "AI 选择动作角度"), ("manual", "手动指定动作角度")], fallback: "sheet")
        if reference == "manual", let people {
            let actions = Set(people.filter(kind: "pose").map { $0["action"] }).sorted()
            bodyModel.picker("action", "动作", actions.map { (.string($0), $0) }, fallback: "Stand")
            bodyModel.picker("view", "角度", [("Front", "正面"), ("Side30", "斜侧面 30°"), ("Side90", "侧面 90°")], fallback: "Front")
        }
        bodyModel.editor("brief", "人物场景", placeholder: "例如：Robert 侧身坐着，Anna 拿手机。留空时使用连入的需求。", rows: 2, limit: 4000)
    }

    private func counts(_ count: Int) -> [(JSONValue, String)] { (1...max(1, count)).map { (.number(Double($0)), String($0)) } }

    private func patch(_ fields: [String: JSONValue]) {
        bodyModel.model.updateParams(bodyModel.id, patch: fields)
    }

    private struct Entry: Identifiable { let id: String; let data: CatalogEntry }

    /// 参考元素可能有上百个。懒加载网格的总高度是估算值，随可见区域变化；节点按屏上高度定尺寸时会互相牵动，
    /// 节点高度来回跳（用户录屏 2026-12-09）。网格放进固定高度的滚动框，节点高度与元素数量无关。
    static let choicesHeight = Labs.listRowHeight * 5

    private func choices(_ entries: [CatalogEntry], pathKey: String, prefix: String) -> some View {
        ScrollView { choiceGrid(entries, pathKey: pathKey, prefix: prefix).padding(Labs.radiusXS) }
            .frame(height: Self.choicesHeight)
            .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
    }

    private func choiceGrid(_ entries: [CatalogEntry], pathKey: String, prefix: String) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.listRowHeight + Labs.radiusL), spacing: Labs.radiusXS)], spacing: Labs.radiusXS) {
            ForEach(entries.map { Entry(id: $0["id"], data: $0) }) { item in
                let entry = item.data
                let id = item.id
                Button {
                    var next = selected
                    if !isStyle && mode == "single" { next = [id] }
                    else if next.contains(id) { next.removeAll { $0 == id } }
                    else if next.count < maximum { next.append(id) }
                    else { bodyModel.model.showNotice("已达到参考选择上限。"); return }
                    patch([selectionKey: .array(next.map(JSONValue.string))])
                } label: {
                    VStack(spacing: Labs.radiusXS) {
                        CanvasBodyThumbnail(picture: .init(bundlePath: prefix + entry[pathKey], title: entry["name"]),
                                            history: bodyModel.history, height: Labs.listRowHeight)
                        Text(entry["name"]).font(Labs.micro).lineLimit(1)
                    }.padding(Labs.radiusXS).background(selected.contains(id) ? Labs.accentSoft : Labs.clear,
                                                        in: RoundedRectangle(cornerRadius: Labs.radiusXS))
                }.buttonStyle(LabsPlainPressStyle())
                 .accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
            }
        }
    }
}
