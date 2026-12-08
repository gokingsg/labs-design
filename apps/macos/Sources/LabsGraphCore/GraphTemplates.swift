import Foundation
import CoreGraphics

public struct GraphTemplate: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let summary: String
    let nodes: [Node]
    let links: [Link]

    struct Node: Equatable {
        let key: String
        let definitionID: String
        let x: Double
        let y: Double
    }

    struct Link: Equatable {
        let source: String
        let sourceHandle: String
        let target: String
        let targetHandle: String

        init(_ source: String, _ sourceHandle: String, _ target: String, _ targetHandle: String) {
            self.source = source; self.sourceHandle = sourceHandle
            self.target = target; self.targetHandle = targetHandle
        }
    }

    /// 坐标相对模板原点；视口定位和可用性检查由调用方负责。
    public func makeDocument(origin: CGPoint = .zero, ids: GraphIDGenerator = .shared) -> GraphDocument {
        let made = nodes.map { node in
            NodeCatalog.makeNode(definitionID: node.definitionID,
                                 position: CGPoint(x: origin.x + node.x, y: origin.y + node.y), ids: ids)
        }
        let idByKey = Dictionary(uniqueKeysWithValues: zip(nodes.map(\.key), made.map(\.id)))
        let edges = links.map { link in
            GraphEdge(id: ids.nextId("e"), source: idByKey[link.source]!, sourceHandle: link.sourceHandle,
                      target: idByKey[link.target]!, targetHandle: link.targetHandle)
        }
        return GraphDocument(nodes: made, edges: edges)
    }
}

public enum GraphTemplates {
    public static func template(_ id: String) -> GraphTemplate? { all.first { $0.id == id } }
}
