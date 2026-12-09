import AppKit
import LabsGraphCore
import SwiftUI

/// 属性栏「运行」区：Alpha 节点的「运行本节点」（网页版节点上的「生成本节点」），以及最近一次运行结果。
/// app 不再提供模拟运行，结果不再区分「模拟」与「真实结果」（用户决定 2026-12-09）。节点体内的完整结果展示归 PC07。集成接线，2026-12-08。
struct CanvasRunSection: View {
    @ObservedObject var model: CanvasPageModel
    let node: GraphNode
    let definition: NodeDefinition

    private var output: NodeOutput? { model.runs.outputs[node.id] }
    private var status: RunStatus? { model.runs.statuses[node.id] }
    private var isAlpha: Bool { if case .alpha = definition.executor { return true } else { return false } }

    var body: some View {
        if isAlpha || status != nil {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                Text("运行").font(Labs.bodyMedium).accessibilityAddTraits(.isHeader)
                if isAlpha && !node.data.bypass { runControl }
                if let status { badges(status) }
                // 运行中不显示上一次的失败原因（与「运行中」矛盾）。
                if let output, !(CanvasNodeBody.isActive(node.id, runs: model.runs) && output.status == .error) {
                    CanvasRunResult(output: output, history: model.runs.environment.historyDirectory)
                }
            }
        }
    }

    @ViewBuilder private var runControl: some View {
        if model.runs.activity == .node(node.id) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在调用 Alpha…").font(Labs.caption).foregroundStyle(Labs.muted)
                Spacer()
                LabsButton(title: "取消", kind: .quiet) { model.runs.cancel() }
            }
        } else {
            LabsButton(title: "运行本节点", symbol: "sparkles", kind: .primary) { model.runNode(node.id) }
                .disabled(model.runs.isRunning)
                .help("调用 Alpha 真实生成，等同网页版节点上的「生成本节点」")
            Text("调用 Alpha 工作流（项目 \(model.runs.projectId)），结果存入本机运行历史。需要先在设置「账号」页登录或导入授权配置。")
                .font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func badges(_ status: RunStatus) -> some View {
        HStack(spacing: 6) {
            LabsBadge(text: Self.label(status), tone: Self.tone(status))
        }
    }

    static func label(_ status: RunStatus) -> String {
        switch status {
        case .idle: return "未运行"
        case .queued: return "排队中"
        case .running: return "运行中"
        case .done: return "完成"
        case .error: return "失败"
        case .skipped: return "已跳过"
        }
    }

    static func tone(_ status: RunStatus) -> LabsBadge.Tone {
        switch status {
        case .running, .queued: return .accent
        case .done: return .success
        case .error: return .danger
        case .idle, .skipped: return .neutral
        }
    }
}

/// 最近一次运行结果：说明文字、候选图缩略图与存档位置。图片在后台读取，不阻塞界面。
struct CanvasRunResult: View {
    let output: NodeOutput
    let history: URL
    @State private var thumbnails: [NSImage] = []

    private var candidates: [JSONValue] { output.result?["candidates"]?.arrayValue ?? [] }
    private var urls: [String] { candidates.compactMap { $0["url"]?.stringValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let notes = output.notes, !notes.isEmpty {
                Text(notes).font(Labs.caption).foregroundStyle(output.status == .error ? Labs.error : Labs.muted)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !candidates.isEmpty {
                Text("候选 \(candidates.count) 张").font(Labs.caption).foregroundStyle(Labs.muted)
            }
            // 图片结果附带的说明文字不在节点里显示，放在这里。
            let result = CanvasBodyResult(output.result)
            if let text = result.text, !CanvasBodyResult.textBelongsInNode(result) {
                Text("生成说明").font(Labs.caption).foregroundStyle(Labs.muted)
                Text(text).font(Labs.body).foregroundStyle(Labs.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !thumbnails.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(thumbnails.indices, id: \.self) { index in
                        Image(nsImage: thumbnails[index]).resizable().scaledToFill()
                            .frame(height: 88).frame(maxWidth: .infinity).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
                            .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).stroke(Labs.hairline, lineWidth: Labs.hairlineWidth))
                            .accessibilityLabel("候选图 \(index + 1)")
                    }
                }
            }
            if let folder = Self.archiveFolder(urls, history: history) {
                LabsButton(title: "在访达中显示存档", symbol: "folder", kind: .quiet) {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            }
        }
        .task(id: urls) {
            let urls = urls, history = history
            thumbnails = await Task.detached(priority: .utility) {
                urls.prefix(6).compactMap { Self.image(for: $0, history: history) }
            }.value
        }
    }

    /// `/api/history/<runId>/<file>`（HistoryArchive 写出的网页版路径）→ 本机历史目录下的文件；
    /// 拒绝跳出历史目录的路径。`data:` 直接解码。平台代理地址（`/api/file/…`）不在本地，不显示。
    nonisolated static func localFile(for url: String, history: URL) -> URL? {
        let prefix = "/api/history/"
        guard url.hasPrefix(prefix) else { return nil }
        let path = url.dropFirst(prefix.count).split(separator: "?").first.map(String.init) ?? ""
        let parts = path.split(separator: "/").compactMap { String($0).removingPercentEncoding }
        guard !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) else { return nil }
        let file = parts.reduce(history) { $0.appendingPathComponent($1) }.standardizedFileURL
        guard file.path.hasPrefix(history.standardizedFileURL.path + "/") else { return nil }
        return file
    }

    nonisolated static func image(for url: String, history: URL) -> NSImage? {
        if url.hasPrefix("data:"), let comma = url.firstIndex(of: ","),
           let data = Data(base64Encoded: String(url[url.index(after: comma)...])) {
            return NSImage(data: data)
        }
        guard let file = localFile(for: url, history: history), let data = try? Data(contentsOf: file) else { return nil }
        return NSImage(data: data)
    }

    static func archiveFolder(_ urls: [String], history: URL) -> URL? {
        guard let file = urls.lazy.compactMap({ localFile(for: $0, history: history) }).first else { return nil }
        let folder = file.deletingLastPathComponent()
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }
}
