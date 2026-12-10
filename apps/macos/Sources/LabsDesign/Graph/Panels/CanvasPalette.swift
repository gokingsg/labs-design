import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct CanvasLibraryGroup: Identifiable {
    let id: String
    let title: String
    let ready: [NodeDefinition]
    let waiting: [NodeDefinition]
}

enum CanvasLibrary {
    static let unavailableReason = "当前 Alpha 项目未接入该能力"
    private static let groups = [("io", "输入与输出"), ("m", "功能模块"), ("lab", "真实执行")]

    static func searchKey(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func search(_ query: String) -> [CanvasLibraryGroup] {
        let key = searchKey(query)
        return groups.compactMap { id, title in
            let matches = NodeCatalog.standard.all.filter {
                $0.group == id && !NodeCatalog.isInternal($0.id) &&
                    (key.isEmpty || $0.title.lowercased().contains(key) || $0.id.lowercased().contains(key))
            }
            guard !matches.isEmpty else { return nil }
            return CanvasLibraryGroup(id: id, title: title, ready: matches.filter { $0.executor != .unavailable },
                                      waiting: matches.filter { $0.executor == .unavailable })
        }
    }

    static func templates(_ query: String) -> [GraphTemplate] {
        let key = searchKey(query)
        return GraphTemplates.all.filter { key.isEmpty || $0.name.lowercased().contains(key) }
    }
}

enum CanvasNodeDrag {
    static let type = UTType(exportedAs: "io.insea.labs-design.canvas-node-definition", conformingTo: .data)

    static func provider(_ id: String) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(Data(id.utf8), nil)
            return nil
        }
        return provider
    }

    static func definitionID(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data.flatMap { String(data: $0, encoding: .utf8) })
            }
        }
    }
}
