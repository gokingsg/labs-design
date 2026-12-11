import Foundation

// WC01 实现（docs/22 §3.2）。WC00 只放空壳，保证其他卡能编译。

public enum BlockPresets: BlockPresetCatalog {
    public static var all: [BlockPreset] { [] }
    public static var categories: [String] { [] }
    public static func preset(_ id: String) -> BlockPreset? { all.first { $0.id == id } }
    public static func makeBlock(_ presetID: String, ids: inout WebsiteIDGenerator) -> WebsiteBlock? { nil }
    public static func makeElement(_ kind: ElementKind, ids: inout WebsiteIDGenerator) -> BlockElement {
        BlockElement(id: ids.make("el"), kind: kind, variant: kind.variants.first ?? "")
    }
    public static func basicWireframe(ids: inout WebsiteIDGenerator) -> [WebsiteBlock] { [] }
}
