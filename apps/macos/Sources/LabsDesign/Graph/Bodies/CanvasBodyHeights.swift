import AppKit
import LabsGraphCore
import LabsGraphRunner
import SwiftUI

/// 节点自然高度（集成负责人补，2026-12-08）。
///
/// 网页版 React Flow 节点不写高度，由内容撑开；`useResultAutoSize.js` 只在用户拖过尺寸后补足结果区。
/// 原生画布没有内容驱动的布局，默认 120 点会把节点体压成紧凑态（只剩「展开」），用户就无法在节点上输入。
/// 这里离屏测量完整节点体的内容高度，交给 `GraphCanvasView.contentHeights`：只影响没有显式高度的节点，
/// 不写文档、不进撤销；用户拖过尺寸的节点保持其尺寸，内容超出时滚动（与源一致）。
@MainActor
final class CanvasBodyHeights {
    /// 影响节点体排版的全部输入：节点本身、上游节点及其运行结果、本节点运行态。
    private struct Signature: Equatable {
        let data: NodeData
        let width: CGFloat
        let incoming: [GraphEdge]
        let upstream: [NodeData?]
        let upstreamOutputs: [NodeOutput?]
        let output: NodeOutput?
        let status: RunStatus?
        /// 只记本节点是否处于运行态（与 CanvasNodeBody.active 同一规则）：全局运行状态变化不应让所有节点重测
        /// ——每个节点离屏排版约 15 ms，整图重测会在运行开始、结束时卡住主线程（用户实测 2026-12-09）。
        let active: Bool
    }

    private var cache: [String: (signature: Signature, height: CGFloat)] = [:]
    /// 已挂载节点体从实际渲染回报的自然高度（与 React Flow / SwiftFlow 量渲染结果同一思路）。
    /// 有它就不再离屏排版第二份：省掉每个约 15 ms 的主线程开销，也不会出现离屏与屏上排版不一致。
    ///
    /// 节点体卸载（缩小到快照、滚出视野）时**保留**这份高度：用户实测（2026-12-09）缩放时节点反复挂载卸载，
    /// 卸载就退回离屏高度、挂载又回报屏上高度，节点高度来回变，内容跳动闪烁。
    /// 改为记下回报时的排版输入（Signature），输入变了才作废、回到离屏测量。
    private var rendered: [String: (height: CGFloat, signature: Signature?)] = [:]

    /// 返回是否有变化（小于 1 点的抖动忽略）。签名在下一次 heights() 时补上当前值。
    func report(_ id: String, height: CGFloat) -> Bool {
        let value = height.rounded(.up)
        guard value.isFinite, value > 0, abs((rendered[id]?.height ?? -1) - value) >= 1 else { return false }
        rendered[id] = (value, nil)
        return true
    }

    func renderedHeight(_ id: String) -> CGFloat? { rendered[id]?.height }
    private var host: NSHostingController<AnyView>?
    private(set) var measurements = 0

    func heights(for model: CanvasPageModel, inset: CGFloat) -> [String: CGFloat] {
        let document = model.document
        let byID = Dictionary(document.nodes.map { ($0.id, $0.data) }, uniquingKeysWith: { _, last in last })
        let edgesByTarget = Dictionary(grouping: document.edges, by: \.target)
        var result: [String: CGFloat] = [:]
        var live: Set<String> = []
        for node in document.nodes where node.height == nil && node.style?.height == nil {
            guard let definition = NodeCatalog.standard.definition(node.data.defId),
                  CanvasBodyFactory.mounts(definition) else { continue }
            live.insert(node.id)
            let width = max(0, (node.width ?? node.style?.width ?? definition.defaultWidth) - 2 * inset)
            let incoming = edgesByTarget[node.id] ?? []
            let signature = Signature(data: node.data, width: width, incoming: incoming,
                                      upstream: incoming.map { byID[$0.source] },
                                      upstreamOutputs: incoming.map { model.runs.outputs[$0.source] },
                                      output: model.runs.outputs[node.id], status: model.runs.statuses[node.id],
                                      active: CanvasNodeBody.isActive(node.id, runs: model.runs))
            if let reported = rendered[node.id] {
                if reported.signature == nil || reported.signature == signature {
                    rendered[node.id] = (reported.height, signature)
                    result[node.id] = Self.clamp(reported.height, definition: definition)
                    continue
                }
                // 回报后排版输入变了（例如缩小时运行结果到达）：旧高度作废；仍挂载的节点体会再回报。
                rendered.removeValue(forKey: node.id)
            }
            if let cached = cache[node.id], cached.signature == signature {
                result[node.id] = cached.height
                continue
            }
            let height = measure(model: model, id: node.id, definition: definition, width: width)
            cache[node.id] = (signature, height)
            result[node.id] = height
        }
        cache = cache.filter { live.contains($0.key) }
        rendered = rendered.filter { live.contains($0.key) }
        return result
    }

    private func measure(model: CanvasPageModel, id: String, definition: NodeDefinition, width: CGFloat) -> CGFloat {
        measurements += 1
        let view = AnyView(CanvasNodeBody(model: model, id: id, definition: definition, measuring: true).frame(width: width))
        let controller: NSHostingController<AnyView>
        if let host { host.rootView = view; controller = host } else { controller = NSHostingController(rootView: view); host = controller }
        let size = controller.sizeThatFits(in: CGSize(width: width, height: CanvasBodyHeights.limit))
        return Self.clamp(size.height.isFinite ? size.height.rounded(.up) : 0, definition: definition)
    }

    private static func clamp(_ measured: CGFloat, definition: NodeDefinition) -> CGFloat {
        // 挂载时低于两倍控件高会进入紧凑态（CanvasNodeBody），文本节点除外；自然高度至少留够完整表单。
        let floor = CanvasNodeBody.textKinds.contains(definition.id) ? 0 : CanvasNodeBody.compactThreshold
        return min(CanvasBodyHeights.limit, max(floor, measured))
    }

    static let limit: CGFloat = 1000
}
