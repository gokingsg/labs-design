import Foundation
import LabsGraphCore

/// 仅转换运行或导出的文档副本；存储与文件类型由宿主决定。
public enum AssetReferenceExpansion {
    public struct Failure: LocalizedError {
        public let nodeID: String
        public let nodeTitle: String
        public let reference: String
        public let underlyingError: Error

        public var errorDescription: String? {
            "节点「\(nodeTitle)」：\(underlyingError.localizedDescription)"
        }
    }

    /// 查找参数任意深度的引用，不检查键名或参数外的字段。
    public static func references(in document: GraphDocument) -> Set<String> {
        var result: Set<String> = []
        func collect(_ value: JSONValue) {
            switch value {
            case .string(let text) where text.hasPrefix("asset:"): result.insert(text)
            case .array(let values): values.forEach(collect)
            case .object(let fields): fields.values.forEach(collect)
            default: break
            }
        }
        for node in document.nodes { node.data.params.values.forEach(collect) }
        return result
    }

    /// 所有引用（包括 `url` 和 `dataUrl` 字段）走同一个解析缓存。
    public static func expand(_ document: GraphDocument, resolve: (String) throws -> String) throws -> GraphDocument {
        var cache: [String: String] = [:]
        var expanded = document
        for index in document.nodes.indices {
            let node = document.nodes[index]
            func substitute(_ value: JSONValue) throws -> JSONValue {
                switch value {
                case .string(let reference) where reference.hasPrefix("asset:"):
                    if let cached = cache[reference] { return .string(cached) }
                    do {
                        let dataURL = try resolve(reference)
                        cache[reference] = dataURL
                        return .string(dataURL)
                    } catch {
                        let title = NodeCatalog.standard.definition(node.data.defId)?.title ?? node.data.defId
                        throw Failure(nodeID: node.id, nodeTitle: title, reference: reference, underlyingError: error)
                    }
                case .array(let values): return .array(try values.map(substitute))
                case .object(let fields): return .object(try fields.mapValues(substitute))
                default: return value
                }
            }
            expanded.nodes[index].data.params = try node.data.params.mapValues(substitute)
        }
        return expanded
    }
}
