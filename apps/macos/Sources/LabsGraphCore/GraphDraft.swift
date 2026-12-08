import Foundation

extension GraphDocument {
    public static func decodeDraft(data: Data) throws -> GraphDocument {
        guard let object = try JSONValue.parse(data).objectValue else { throw GraphDecodingError("草稿应为对象") }
        // 避免契约的 Int 转换在超出表示范围时触发运行时错误。
        if let version = object["schemaVersion"]?.doubleValue, Int(exactly: version) == nil {
            throw GraphDecodingError("草稿版本必须为有效整数")
        }
        var document = try GraphDocument(object: object)
        // PC00 的 Optional 不能区分缺省与显式 null。已知属性非空时优先，
        // 否则让 extra 按原样写回网页版实际会保存的 null。
        if object["viewport"] == .null { document.extra["viewport"] = .null }
        for (i, edge) in (object["edges"]?.arrayValue ?? []).enumerated() {
            for key in ["sourceHandle", "targetHandle"] where edge[key] == .null {
                document.edges[i].extra[key] = .null
            }
        }
        return document
    }

    /// 紧凑 JSON，递归排序对象键；节点和连线等数组保持原有顺序。
    public func encodeDraft() throws -> Data {
        var draft = self
        // 调用方可手动写入 extra，保存时也不让这些运行态字段入盘。
        for i in draft.nodes.indices {
            draft.nodes[i].data.extra = draft.nodes[i].data.extra.removing(NodeData.runtimeKeys)
        }
        for i in draft.edges.indices { draft.edges[i].extra.removeValue(forKey: "selected") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(draft)
    }
}
