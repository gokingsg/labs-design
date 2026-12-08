import Foundation

public enum NodeCatalog {
    public static let standard = StaticNodeRegistry(definitions)

    /// 网页版原子能力只登记在注册表中，不在节点库展示。
    public static func isInternal(_ definitionID: String) -> Bool { internalIDs.contains(definitionID) }

    public static func idPrefix(for definitionID: String) -> String {
        definitionID.lowercased().replacingOccurrences(of: ".", with: "")
    }

    public static func makeNode(definitionID: String, position: CGPoint,
                                ids: GraphIDGenerator = .shared) -> GraphNode {
        let definition = standard.definition(definitionID)
        return GraphNode(id: ids.nextId(idPrefix(for: definitionID)), type: components[definitionID] ?? "sea",
                         position: position, style: NodeStyle(width: definition?.defaultWidth ?? 208),
                         data: NodeData(defId: definitionID, params: definition?.defaultParams ?? [:]))
    }
}

public final class GraphIDGenerator: @unchecked Sendable {
    public static let shared = GraphIDGenerator()
    private let lock = NSLock()
    private var counter: UInt64 = 0
    private let milliseconds: @Sendable () -> Int64

    public init(milliseconds: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.milliseconds = milliseconds
    }

    /// nodeFactory.nextId：毫秒十进制时间转 base36，随后拼接十进制计数，不加分隔符。
    public func nextId(_ prefix: String? = nil) -> String {
        let timestamp = milliseconds()
        lock.lock()
        counter += 1
        let count = counter
        lock.unlock()
        let name = prefix.flatMap { $0.isEmpty ? nil : $0 } ?? "n"
        return "\(name)_\(String(timestamp, radix: 36))\(count)"
    }
}
