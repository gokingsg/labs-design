import AppKit
import LabsGraphCore
import LabsGraphRunner
import SwiftUI

@MainActor
enum CanvasBodyPresentation {
    static let styles: Set<String> = ["design.slideStyle", "design.slideStyleAuto"]
    static let kinds = styles.union(["design.presentation"])

    static func selected(_ output: NodeOutput, node: GraphNode) -> JSONValue? {
        guard let value = output.ports["style"], output.status != .error else { return nil }
        return RunnerInputs.resolveSlideStyle(value, output: output, upstream: node)
    }

    static func choose(_ direction: JSONValue, id: String, model: CanvasPageModel) -> Bool {
        guard !model.runs.isRunning, let node = model.document.nodes.first(where: { $0.id == id }),
              styles.contains(node.data.defId), !node.data.bypass, let output = model.runs.outputs[id],
              output.result?["candidates"]?.arrayValue?.contains(where: { $0["id"] == direction && $0["ok"] == true }) == true else { return false }
        model.bodyEdits.flush()
        guard var current = model.document.nodes.first(where: { $0.id == id }) else { return false }
        current.data.params["selectedDirection"] = direction
        guard let selected = selected(output, node: current), var fields = selected.objectValue else { return false }
        fields["mock"] = .bool(output.mock)
        if output.mock {
            // The runner's legacy string fallback treats the value as real after app restart.
            // Keep replay data in params.value, but don't give that fallback a serialized string to run.
            current.data.params["value"] = .object(fields)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(JSONValue.object(fields)), let text = String(data: data, encoding: .utf8) else { return false }
            current.data.params["value"] = .string(text)
        }
        return model.apply(.setParams(id, current.data.params))
    }

    static func inputs(_ body: CanvasNodeBody) -> some View {
        let isDeck = body.key == "design.presentation"
        let brief = isDeck ? "主题、受众、逐页要点、数据及来源；也可连接文本输入。"
            : "可选：想要的感觉、使用场景、需要避免的元素；也可连接文本输入。"
        return VStack(alignment: .leading, spacing: Labs.radiusM) {
            if isDeck {
                if let input = body.incoming("style").first, let output = body.model.runs.outputs[input.source.id],
                   let style = selected(output, node: input.source), let spec = style["spec"] {
                    body.hint("风格 · \(spec["name"]?.stringValue ?? "已选用")\(output.mock ? " · 模拟" : "")")
                    CanvasBodyPresentationPalette(spec: spec)
                } else { body.hint("请连接 PPT 样式节点并选用一个风格。") }
                body.picker("pageCount", "总页数", (2...30).map { (.number(Double($0)), "\($0) 页") }, fallback: 10)
            }
            if let wired = body.upstreamText("brief") {
                body.hint(wired.isEmpty ? "已连接的文本内容尚不可用。" : "上游文本：\(wired)").lineLimit(4)
            } else {
                body.editor("brief", isDeck ? "演示内容" : "风格描述", placeholder: brief, rows: isDeck ? 4 : 2,
                            limit: isDeck ? 30000 : 4000)
            }
            if isDeck {
                body.hint("标志 · \(body.upstreamPictures("logo").count)　图片 · \(body.upstreamPictures("attachments").count)/6")
                body.hint("输出为 HTML，不是可编辑 PPTX。")
            } else {
                body.hint("参考图 · \(body.upstreamPictures("refs").count)/4　色板 · \(body.incoming("palette").isEmpty ? "可选" : "已连接")")
            }
        }
    }

    static func canRun(_ body: CanvasNodeBody) -> Bool {
        guard kinds.contains(body.key) else { return true }
        let wired = body.upstreamText("brief")
        let brief = (wired ?? body.params["brief"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if wired != nil && brief.isEmpty { return false }
        if body.key == "design.presentation" {
            return !brief.isEmpty && body.incoming("style").contains { connection in
                guard let output = body.model.runs.outputs[connection.source.id] else { return false }
                return selected(output, node: connection.source) != nil
            }
        }
        return !brief.isEmpty || !body.upstreamPictures("refs").isEmpty
    }
}

struct CanvasBodyPresentationResults: View {
    let bodyModel: CanvasNodeBody
    let output: NodeOutput
    let result: JSONValue
    @State private var preview: CanvasBodyDeckPreview.Selection?
    @State private var notice: String?

    var body: some View {
        Group {
            if result["type"] == "slideStyle" { styles }
            else if result["type"] == "deck" { deck }
        }.sheet(item: $preview) { CanvasBodyDeckPreview(selection: $0, history: bodyModel.history) }
    }

    private var styles: some View {
        let candidates = result["candidates"]?.arrayValue ?? []
        let current = bodyModel.node.flatMap { CanvasBodyPresentation.selected(output, node: $0) }
        return VStack(alignment: .leading, spacing: Labs.radiusM) {
            if let understanding = result["understanding"]?.stringValue, !understanding.isEmpty {
                bodyModel.hint("需求理解：\(understanding)").lineLimit(3)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.listRowHeight * 2), spacing: Labs.radiusS)], spacing: Labs.radiusM) {
                ForEach(candidates.indices, id: \.self) { index in
                    let candidate = candidates[index]
                    let chosen = current?["direction"] != nil && candidate["id"] == current?["direction"]
                    let spec = candidate["spec"] ?? .null
                    let label = candidate["label"]?.stringValue ?? "方案 \(index + 1)"
                    let name = spec["name"]?.stringValue ?? label
                    let pages = candidate["pages"]?.arrayValue ?? []
                    VStack(alignment: .leading, spacing: Labs.radiusXS) {
                        if candidate["ok"] == true {
                            slideButton(pages, index: 0, title: name, height: Labs.listRowHeight)
                            Text(name).font(Labs.bodyMedium).lineLimit(2).help(label)
                            CanvasBodyPresentationPalette(spec: spec)
                            let type = spec["typography"]
                            let fonts = [type?["heading"]?["family"]?.stringValue, type?["body"]?["family"]?.stringValue]
                                .compactMap { $0 }.filter { !$0.isEmpty }
                            Text(fonts.isEmpty ? "字体未标注" : fonts.joined(separator: " / ")).font(Labs.micro).lineLimit(2)
                            if let direction = candidate["id"], CanvasBodyPresentation.styles.contains(bodyModel.key) {
                                LabsButton(title: chosen ? "已选用" : "选用", kind: .quiet) {
                                    _ = CanvasBodyPresentation.choose(direction, id: bodyModel.id, model: bodyModel.model)
                                }.disabled(chosen || bodyModel.running)
                            }
                        } else {
                            LabsBadge(text: "未完成", tone: .danger)
                            Text(label).font(Labs.body).lineLimit(2)
                            if let error = candidate["error"]?.stringValue { bodyModel.hint(error).lineLimit(2).help(error) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(Labs.radiusS)
                        .background(chosen ? Labs.accentSoft : Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                }
            }
            if let pages = current?["pages"]?.arrayValue, !pages.isEmpty {
                bodyModel.hint("选用方案 · 关键页")
                pageGrid(pages, title: current?["spec"]?["name"]?.stringValue ?? "关键页")
            }
        }
    }

    private var deck: some View {
        let pages = result["pages"]?.arrayValue ?? []
        let title = result["title"]?.stringValue ?? "演示文稿"
        return VStack(alignment: .leading, spacing: Labs.radiusM) {
            Text("\(title) · \(pages.count) 页").font(Labs.bodyMedium)
            if let revised = result["review"]?["revised"]?.doubleValue {
                bodyModel.hint("审查 · 优化 \(revised.formatted()) / \(pages.count) 页")
            }
            pageGrid(pages, title: title)
            CanvasBodyDeckActions(reference: result["deckUrl"]?.stringValue, history: bodyModel.history,
                                  measuring: bodyModel.measuring) { notice = $0 }
            if let notice { bodyModel.hint(notice) }
        }
    }

    private func pageGrid(_ pages: [JSONValue], title: String) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.listRowHeight + Labs.radiusM), spacing: Labs.radiusS)],
                  spacing: Labs.radiusS) {
            ForEach(pages.indices, id: \.self) { index in
                VStack(spacing: Labs.radiusXS) {
                    slideButton(pages, index: index, title: title, height: Labs.controlHeight)
                    Text(CanvasBodyDeckPreview.label(pages[index], index)).font(Labs.micro).lineLimit(1)
                }
            }
        }
    }

    private func slideButton(_ pages: [JSONValue], index: Int, title: String, height: CGFloat) -> some View {
        let page = pages.indices.contains(index) ? pages[index] : .null
        return Button {
            guard !pages.isEmpty else { return }
            preview = .init(title: title, pages: pages, index: index, mock: output.mock,
                            deckRef: result["deckUrl"]?.stringValue)
        } label: {
            CanvasBodySlideImage(reference: page["url"]?.stringValue, title: CanvasBodyDeckPreview.label(page, index),
                                 history: bodyModel.history, height: height, measuring: bodyModel.measuring)
        }.buttonStyle(LabsPlainPressStyle()).accessibilityLabel("放大预览：\(CanvasBodyDeckPreview.label(page, index))")
    }
}

private struct CanvasBodyPresentationPalette: View {
    let spec: JSONValue
    var body: some View {
        let colors = spec["palette"]?.arrayValue ?? []
        HStack(spacing: Labs.radiusXS) {
            ForEach(colors.indices, id: \.self) { index in
                let color = colors[index]
                let hex = color["hex"]?.stringValue ?? ""
                RoundedRectangle(cornerRadius: Labs.radiusXS).fill(CanvasBodySwatches.swatch(hex) ?? Labs.wash)
                    .frame(height: Labs.radiusM)
                    .help([hex, color["role"]?.stringValue, color["usage"]?.stringValue].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }
}

struct CanvasBodyDeckActions: View {
    let reference: String?
    let history: URL
    var measuring = false
    let report: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Labs.radiusS) { actions }
            VStack(alignment: .leading, spacing: Labs.radiusXS) { actions }
        }
    }

    @ViewBuilder private var actions: some View {
        LabsButton(title: "在访达中显示", symbol: "folder", kind: .quiet) {
            guard let file = CanvasBodyArchiveFile.reference(reference, history: history), file.lastPathComponent == "deck.html" else {
                report("整套文稿存档缺失。"); return
            }
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }.disabled(measuring)
        LabsButton(title: "导出 HTML", symbol: "square.and.arrow.up", kind: .quiet) {
            do {
                guard let parts = CanvasBodyArchiveFile.parts(reference) else { throw CanvasFileError("整套文稿存档缺失。") }
                try CanvasBodyExport(history: history, id: parts.id, filename: parts.name, kind: .deck).choose(report: report)
            } catch { report(error.localizedDescription) }
        }.disabled(measuring)
    }
}

struct CanvasBodyDeckPreview: View {
    struct Selection: Identifiable {
        let id = UUID()
        let title: String
        let pages: [JSONValue]
        let index: Int
        let mock: Bool
        let deckRef: String?
    }
    let selection: Selection
    let history: URL
    var cache: CanvasBodySlideCache? = nil
    @State private var current: Int?
    @State private var draft = false
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss

    static func label(_ page: JSONValue, _ index: Int) -> String {
        [page["title"]?.stringValue, page["label"]?.stringValue].compactMap { $0 }.first { !$0.isEmpty } ?? "第 \(index + 1) 页"
    }

    var body: some View {
        let index = current ?? selection.index
        let page = selection.pages[index]
        let title = Self.label(page, index)
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack {
                Text(selection.title).font(Labs.title).lineLimit(1)
                if selection.mock { LabsBadge(text: "模拟", tone: .warning) }
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("\(index + 1) / \(selection.pages.count) · \(title)").font(Labs.bodyMedium)
            if let issues = page["review"]?["issues"]?.stringValue, !issues.isEmpty {
                Text(issues).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(2).help(issues)
            }
            CanvasBodySlideImage(reference: page[draft ? "draftUrl" : "url"]?.stringValue, title: title,
                                 history: history, height: Labs.settingsHeight - 2 * Labs.toolbarHeight, cache: cache)
            HStack {
                LabsButton(title: "上一页", symbol: "chevron.left", kind: .quiet) { move(index - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(index == 0)
                LabsButton(title: "下一页", symbol: "chevron.right", kind: .quiet) { move(index + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(index + 1 == selection.pages.count)
                if page["draftUrl"] != nil { LabsButton(title: draft ? "查看终稿" : "对比初稿", kind: .quiet) { draft.toggle() } }
                Spacer()
                if let ref = selection.deckRef { CanvasBodyDeckActions(reference: ref, history: history) { notice = $0 } }
            }
            if let notice { Text(notice).font(Labs.caption).foregroundStyle(Labs.muted) }
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
    }

    private func move(_ index: Int) {
        guard selection.pages.indices.contains(index) else { return }
        current = index; draft = false
    }
}
