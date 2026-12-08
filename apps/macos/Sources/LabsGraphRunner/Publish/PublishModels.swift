import Foundation
import LabsGraphCore

/// Shape sent by the web canvas, without React Flow layout or runtime state.
public struct PublishedGraph: Codable {
    public struct Node: Codable {
        public var id: String
        public var defId: String
        public var params: [String: JSONValue]?
    }
    public struct Edge: Codable {
        public var from: String
        public var fromPort: String?
        public var to: String
        public var toPort: String?
    }
    public var nodes: [Node]
    public var edges: [Edge]

    public init(_ document: GraphDocument) {
        // App.jsx passes executionGraph(toGraph(...)) to PublishDialog.
        let unavailable = Set(document.nodes.filter {
            NodeCatalog.standard.definition($0.data.defId)?.executor == .unavailable
        }.map(\.id))
        nodes = document.nodes.filter { !$0.data.bypass && !unavailable.contains($0.id) }
            .map { Node(id: $0.id, defId: $0.data.defId, params: $0.data.params) }
        edges = GraphRules.executionEdges(nodes: document.nodes, edges: document.edges, unavailableNodeIDs: unavailable)
            .compactMap { edge in
                guard let source = edge.source else { return nil }
                return Edge(from: source, fromPort: edge.sourceHandle, to: edge.target, toPort: edge.targetHandle)
            }
    }

    public func only(_ id: String) -> Self {
        var graph = self
        graph.nodes = nodes.filter { $0.id == id }
        graph.edges = []
        return graph
    }

    public var document: GraphDocument {
        Self.document(nodes: nodes, edges: edges)
    }

    static func document(nodes: [Node], edges: [Edge]) -> GraphDocument {
        GraphDocument(nodes: nodes.enumerated().map { index, node in
            GraphNode(id: node.id, position: CGPoint(x: index * 320, y: 0),
                      data: NodeData(defId: node.defId, params: node.params ?? [:]))
        }, edges: edges.enumerated().map { index, edge in
            GraphEdge(id: "publish-edge-\(index)", source: edge.from, sourceHandle: edge.fromPort,
                      target: edge.to, targetHandle: edge.toPort)
        })
    }
}

public struct PublishedVersion: Decodable, Identifiable {
    public let version: Int
    public let publishedAt: String
    public let definition: CompiledGraph
    public var id: Int { version }

    public var document: GraphDocument {
        PublishedGraph.document(nodes: definition.nodes.map { .init(id: $0.id, defId: $0.defId, params: $0.params) },
            edges: definition.edges.map { .init(from: $0.from, fromPort: $0.fromPort, to: $0.to, toPort: $0.toPort) })
    }
}

public struct PublishedWorkflow: Decodable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let draft: PublishedGraph
    public let versions: [PublishedVersion]
}

public struct PublishedJob: Decodable, Identifiable, Sendable {
    public enum Status: String, Decodable, Sendable {
        case queued, running, failed, succeeded
        public var label: String {
            switch self {
            case .queued: "排队中"
            case .running: "运行中"
            case .failed: "失败"
            case .succeeded: "完成"
            }
        }
    }
    public let id: String
    public let workflowId: String
    public let projectId: String?
    public let version: Int
    public let requestId: String?
    public let status: Status
    public let createdAt: String
    public let startedAt: String?
    public let finishedAt: String?
    public let currentNode: String?
    public let completedNodes: [String]
    public let totalNodes: Int
    public let result: JSONValue?
    public let error: String?
    public let mock: Bool?
}

public enum PublishInputs {
    /// workflows.js:95–106. Preserve the original string and count JS UTF-16 units.
    public static func validate(_ inputs: JSONValue, fields: [CompiledGraph.Field]) throws -> [String: JSONValue] {
        guard let values = inputs.objectValue else { throw GraphRuleError("inputs 必须是对象。") }
        var checked: [String: JSONValue] = [:]
        for field in fields {
            let raw = values[field.key]
            let value = raw == .null ? field.defaultValue : raw ?? field.defaultValue
            guard let value, value != .null, value != .string("") else {
                if field.required { throw GraphRuleError("请填写\(field.label)。") }
                continue
            }
            if field.type == .text {
                let limit = field.key.hasSuffix(".instruction") ? 2000 : 4000
                guard let text = value.stringValue, !JSStringify.trim(text).isEmpty, text.utf16.count <= limit else {
                    throw GraphRuleError("\(field.label)长度或格式不正确。")
                }
            }
            if field.type == .image {
                let valid = value.stringValue?.hasPrefix("data:image/") == true || value["fileId"]?.stringValue != nil
                    || value["assetId"]?.stringValue != nil || (value["historyId"]?.stringValue != nil && value["file"]?.stringValue != nil)
                guard valid else { throw GraphRuleError("\(field.label)需要上传图片或提供素材引用。") }
            }
            checked[field.key] = value
        }
        return checked
    }
}
