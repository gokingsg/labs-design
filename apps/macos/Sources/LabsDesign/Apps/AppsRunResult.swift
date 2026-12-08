import LabsGraphCore
import LabsGraphRunner
import SwiftUI

struct AppsRunResult: View {
    let job: PublishedJob
    let definition: CompiledGraph
    let history: URL

    private var candidates: [JSONValue] { job.result?["candidates"]?.arrayValue ?? [] }
    private var texts: [String] {
        let values = [job.result?.stringValue, job.result?["text"]?.stringValue, job.result?["prompt"]?.stringValue,
                      job.result?["plan"]?.stringValue]
        var seen: Set<String> = []
        return values.compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var body: some View {
        LabsPanel {
            VStack(alignment: .leading, spacing: Labs.radiusL) {
                HStack {
                    Text(job.status == .succeeded ? "运行结果" : "运行进度").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    Spacer()
                    LabsBadge(text: job.status.label, tone: statusTone)
                    if job.mock == true { LabsBadge(text: "模拟", tone: .warning) }
                    else if job.status == .succeeded, job.result != nil { LabsBadge(text: "真实结果", tone: .success) }
                }
                if job.status == .queued || job.status == .running {
                    ProgressView(value: Double(job.completedNodes.count), total: Double(max(1, job.totalNodes)))
                        .tint(Labs.link)
                }
                Label("已完成 \(job.completedNodes.count) / \(job.totalNodes) 个节点", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                if let id = job.currentNode, let node = definition.nodes.first(where: { $0.id == id }), job.status != .succeeded {
                    Text("当前节点 · \(NodeCatalog.standard.definition(node.defId)?.title ?? node.defId)")
                        .font(Labs.caption).foregroundStyle(Labs.muted)
                }
                if let error = job.error { AppsError(text: error) }
                if job.status == .succeeded {
                    if job.mock == true { LabsHint(text: "模拟回放，未调用真实平台。") }
                    ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                        Text(verbatim: text).font(Labs.body).foregroundStyle(Labs.ink).textSelection(.enabled)
                    }
                    if !candidates.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.coverHeight), spacing: Labs.radiusM)], spacing: Labs.radiusM) {
                            ForEach(Array(candidates.enumerated()), id: \.offset) { index, candidate in
                                let title = candidate["title"]?.stringValue ?? "候选 \(index + 1)"
                                VStack(alignment: .leading, spacing: Labs.radiusS) {
                                    if let picture = CanvasBodyPicture(value: candidate, title: title) {
                                        CanvasBodyThumbnail(picture: picture, history: history, height: Labs.coverHeight)
                                    } else { LabsHint(text: "此候选没有可预览的图片。") }
                                    Text(verbatim: title).font(Labs.caption).foregroundStyle(Labs.ink)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else if texts.isEmpty { LabsHint(text: "本次运行未返回可预览的结果。") }
                    HStack {
                        LabsButton(title: "采用结果") {}.disabled(true).help("待接入：X04")
                        LabsButton(title: "存入素材") {}.disabled(true).help("待接入：X04")
                        Text("待接入").font(Labs.micro).foregroundStyle(Labs.muted)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var statusTone: LabsBadge.Tone {
        switch job.status {
        case .queued: .neutral
        case .running: .accent
        case .failed: .danger
        case .succeeded: .success
        }
    }
}
