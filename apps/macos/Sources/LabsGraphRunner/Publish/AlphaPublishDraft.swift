import Foundation
import LabsGraphCore

/// Offline port of shared/alpha-publish.js and server/alpha-publish.js. The manifest
/// retains only explicitly allowed settings, never node inputs, caches, or results.
public enum AlphaPublishDraft {
    public enum Scope: String, CaseIterable {
        case all, connected, selected
        public var label: String {
            switch self {
            case .all: "整个画布"
            case .connected: "当前相连功能链"
            case .selected: "仅所选节点"
            }
        }
    }
    public struct Project {
        public var id: String
        public var name: String
        public var workflows: [String: String]
        public init(id: String, name: String, workflows: [String: String]) {
            self.id = id; self.name = name; self.workflows = workflows
        }
    }
    private struct Descriptor {
        var title: String
        var role: String?
        var inputs: [(String, String)]
        var outputs: [(String, String)]
        var multi: Set<String>
        init(_ title: String, _ role: String?, _ inputs: [(String, String)], _ outputs: [(String, String)], _ multi: Set<String> = []) {
            self.title = title; self.role = role; self.inputs = inputs; self.outputs = outputs; self.multi = multi
        }
    }
    private static let descriptors: [String: Descriptor] = [
        "io.brief": .init("输入 · 需求文字", nil, [], [("text", "text")]),
        "io.image": .init("输入 · 参考图片", nil, [("image", "image")], [("image", "image")], ["image"]),
        "prompt.creative": .init("提示词优化", "creative", [("brief", "text"), ("refs", "image")], [("prompt", "text")]),
        "design.slideStyle": .init("PPT · 样式探索", "slideStyle", [("brief", "text"), ("refs", "image"), ("palette", "palette")],
                                  [("style", "slideStyle")], ["refs"]),
        "design.slideStyleAuto": .init("PPT · 风格自拟", "slideStyleAuto", [("brief", "text"), ("refs", "image"), ("palette", "palette")],
                                      [("style", "slideStyle")], ["refs"]),
        "design.presentation": .init("生成 · PPT 整套演示", "deck", [("brief", "text"), ("style", "slideStyle"), ("logo", "image"),
                                                                   ("attachments", "image")], [("presentation", "presentation")], ["attachments"]),
        "design.palette": .init("品牌 · 五色色板", nil, [("image", "image")], [("palette", "palette")]),
        "io.output": .init("输出 · 结果", nil, [("result", "any")], []),
    ]

    public static func scoped(_ graph: PublishedGraph, scope: Scope, selectedID: String?) throws -> PublishedGraph {
        guard !graph.nodes.isEmpty else { throw GraphRuleError("画布中还没有可交接的功能。") }
        if scope == .all { return graph }
        guard let selectedID, graph.nodes.contains(where: { $0.id == selectedID }) else {
            throw GraphRuleError("请先选择功能链中的一个节点。")
        }
        var ids: Set<String> = [selectedID]
        if scope == .connected {
            var changed = true
            while changed {
                let count = ids.count
                for edge in graph.edges where ids.contains(edge.from) || ids.contains(edge.to) { ids.insert(edge.from); ids.insert(edge.to) }
                changed = ids.count != count
            }
        }
        var result = graph
        result.nodes = graph.nodes.filter { ids.contains($0.id) }
        result.edges = graph.edges.filter { ids.contains($0.from) && ids.contains($0.to) }
        return result
    }

    public static let filename = "alpha-frontend-framework.json"

    public static func prepare(_ graph: PublishedGraph, name: String, requirements: String, project: Project,
                               scope: Scope, selectedID: String?, now: Date = Date()) throws -> JSONValue {
        let title = JSStringify.trim(name)
        guard !title.isEmpty, name.utf16.count <= 100 else { throw GraphRuleError("请填写 1–100 字的功能名称。") }
        guard requirements.utf16.count <= 4000 else { throw GraphRuleError("页面要求最多 4000 字。") }
        guard digits(project.id) else { throw GraphRuleError("请先选择 Alpha 项目。") }
        let selected = try scoped(graph, scope: scope, selectedID: selectedID)
        var nodes: [String: PublishedGraph.Node] = [:]
        var indegree: [String: Int] = [:]
        for node in selected.nodes {
            guard !node.id.isEmpty, nodes[node.id] == nil else { throw GraphRuleError("画布存在重复或无效的节点。") }
            guard descriptors[node.defId] != nil else {
                throw GraphRuleError("“\(node.defId)”尚未接入 Alpha 前端交接。当前支持需求文字、参考图片、提示词优化、PPT 样式探索、风格自拟、五色色板、整套生成和结果输出。")
            }
            nodes[node.id] = node; indegree[node.id] = 0
        }
        var occupied: [String: Set<String>] = [:]
        var edges: [JSONValue] = []
        for edge in selected.edges {
            guard let a = nodes[edge.from].flatMap({ descriptors[$0.defId] }),
                  let b = nodes[edge.to].flatMap({ descriptors[$0.defId] }) else { throw GraphRuleError("画布连线指向了不存在的节点。") }
            guard let from = edge.fromPort, let to = edge.toPort,
                  let out = a.outputs.first(where: { $0.0 == from })?.1,
                  let input = b.inputs.first(where: { $0.0 == to })?.1, input == "any" || input == out else {
                throw GraphRuleError("画布连线的端口不存在或类型不匹配。")
            }
            if !occupied[edge.to, default: []].insert(to).inserted, !b.multi.contains(to) { throw GraphRuleError("同一输入端口存在多条连线。") }
            indegree[edge.to, default: 0] += 1
            edges.append(["from": .string(edge.from), "fromPort": .string(from), "to": .string(edge.to), "toPort": .string(to)])
        }
        var queue = selected.nodes.map(\.id).filter { indegree[$0] == 0 }, order: [String] = []
        while !queue.isEmpty {
            let id = queue.removeFirst(); order.append(id)
            for edge in selected.edges where edge.from == id {
                indegree[edge.to, default: 0] -= 1
                if indegree[edge.to] == 0 { queue.append(edge.to) }
            }
        }
        guard order.count == nodes.count else { throw GraphRuleError("画布存在循环连线，请先调整后再交接。") }
        var workflows: [JSONValue] = [], roles: Set<String> = []
        let manifestNodes: [JSONValue] = try order.enumerated().map { index, id in
            let node = nodes[id]!, d = descriptors[node.defId]!
            var result: [String: JSONValue] = ["id": .string(id), "ref": .string("N\(index + 1)"), "defId": .string(node.defId),
                "title": .string(d.title), "execution": d.role == nil ? "browser" : "alpha-workflow",
                "inputs": .array(d.inputs.map { ["name": .string($0.0), "type": .string($0.1), "multiple": .bool(d.multi.contains($0.0))] }),
                "outputs": .array(d.outputs.map { ["name": .string($0.0), "type": .string($0.1)] }), "params": [:]]
            if let role = d.role {
                guard let workflow = project.workflows[role], digits(workflow) else {
                    throw GraphRuleError("当前项目尚未配置“\(d.title)”对应的 Alpha 工作流。")
                }
                let url = "https://ai.insea.io/workflows/\(workflow)"
                result["workflow"] = ["id": .string(workflow), "url": .string(url)]
                if roles.insert(role).inserted { workflows.append(["role": .string(role), "title": .string(d.title), "id": .string(workflow), "url": .string(url)]) }
            }
            if node.defId == "prompt.creative" { result["params"] = ["designMode": node.params?["designMode"] == "logo" ? "logo" : "general"] }
            if node.defId == "design.presentation" {
                let raw = node.params?["pageCount"]
                let count = raw?.doubleValue ?? raw?.stringValue.flatMap { Double(JSStringify.trim($0)) } ?? 0
                result["params"] = ["pageCount": .number(count.rounded() == count && (2...30).contains(count) ? count : 10)]
            }
            return .object(result)
        }
        guard !workflows.isEmpty else { throw GraphRuleError("请在交接范围中包含至少一个 Alpha 功能节点。") }
        let selections: [JSONValue] = selected.edges.filter { $0.toPort == "style" && nodes[$0.to]?.defId == "design.presentation" }
            .map { ["afterNode": .string($0.from), "beforeNode": .string($0.to), "type": "select-style", "policy": "user-selects-then-explicitly-starts-next-step"] }
        let definitions = Set(nodes.values.map(\.defId))
        var resources: [String] = []
        if !definitions.isDisjoint(with: ["design.slideStyle", "design.slideStyleAuto"]) { resources += ["slideSkeletons", "slideDocument"] }
        if definitions.contains("design.slideStyle") { resources.append("styleLibrary") }
        if definitions.contains("design.presentation") { resources += ["keyLayouts"] + (resources.contains("slideDocument") ? [] : ["slideDocument"]) }
        if definitions.contains("design.palette") { resources.append("palette") }
        let projectURL = "https://ai.insea.io/projects/\(project.id)"
        let manifest: JSONValue = [
            "schemaVersion": "sea-alpha-frontend/2", "name": .string(title), "requirements": .string(JSStringify.trim(requirements)),
            "project": ["id": .string(project.id), "name": .string(project.name.isEmpty ? project.id : project.name), "url": .string(projectURL),
                        "assistantUrl": .string(projectURL + "/workflows?buff=true")],
            "dataPolicy": "framework-only", "nodes": .array(manifestNodes), "edges": .array(edges), "order": .array(order.map(JSONValue.string)),
            "workflows": .array(workflows), "selections": .array(selections), "resourceKeys": .array(resources.map(JSONValue.string)),
            "versionPolicy": "latest-published-on-each-new-run", "runtimeContentIncluded": false, "generatedResultsIncluded": false,
        ]
        return ["format": "sea-alpha-frontend-framework/1", "delivery": "upload-json-file",
                "createdAt": .string(now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))),
                "task": .string(AlphaPublishInstructions.task(manifest)), "manifest": manifest,
                "recipes": AlphaPublishInstructions.recipes(definitions),
                "resourceDependencies": .array(resources.map { ["key": .string($0), "included": false,
                    "description": .string(AlphaPublishInstructions.dependencies[$0] ?? "")] })]
    }

    private static func digits(_ value: String) -> Bool { !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) } }
}
