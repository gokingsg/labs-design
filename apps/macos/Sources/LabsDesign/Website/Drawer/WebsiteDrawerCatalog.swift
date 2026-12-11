import Foundation
import LabsWebsiteCore
import UniformTypeIdentifiers

/// 模板只提供内部类型，避免被接收素材纯文本的元素拦截。素材保留两种表示。
enum WebsiteDrawerDrag {
    static let preset = UTType(exportedAs: "design.labs.website-preset")
    static let asset = UTType(exportedAs: "design.labs.website-asset")

    static func provider(_ payload: WebsiteDragPayload) -> NSItemProvider {
        let type: UTType
        switch payload { case .preset: type = preset; case .asset, .source: type = asset }
        let text = payload.string
        let provider: NSItemProvider
        switch payload {
        case .preset: provider = NSItemProvider()
        case .asset, .source: provider = NSItemProvider(object: text as NSString)
        }
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { complete in
            complete(Data(text.utf8), nil)
            return nil
        }
        return provider
    }

    static func read(_ provider: NSItemProvider, type: UTType, receive: @escaping @MainActor (String) -> Void) {
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            guard let data, let value = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in receive(value) }
        }
    }
}

enum WebsiteDrawerCatalog {
    struct Section<Value>: Identifiable {
        let title: String
        let entries: [Value]
        var id: String { title }
    }

    static func presets(_ query: String) -> [Section<BlockPreset>] {
        let entries = BlockPresets.all.filter { matches(query, in: [$0.name, $0.id, $0.summary, $0.category]) }
        return sections(BlockPresets.categories, entries: entries, category: \.category)
    }

    static func styles(_ query: String) -> [Section<SiteStyle>] {
        let entries = SiteStyles.all.filter {
            matches(query, in: [$0.name, $0.id, $0.description, $0.platformTitle, font($0)])
        }
        return sections(["内置", "网页", "应用", "小程序"], entries: entries, category: \.platformTitle)
    }

    static func font(_ style: SiteStyle) -> String {
        style.typography?.family ?? "系统字体"
    }

    private static func matches(_ query: String, in fields: [String]) -> Bool {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty || fields.contains { $0.localizedStandardContains(key) }
    }

    private static func sections<Value>(_ order: [String], entries: [Value], category: KeyPath<Value, String>) -> [Section<Value>] {
        let groups = Dictionary(grouping: entries, by: { $0[keyPath: category] })
        return order.compactMap { title in groups[title].map { Section(title: title, entries: $0) } }
    }
}
