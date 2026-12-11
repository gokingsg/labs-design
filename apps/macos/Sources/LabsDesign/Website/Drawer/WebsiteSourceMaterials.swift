import Foundation
import LabsWebsiteCore

/// 来源筛选只影响来源素材，不影响项目图片分组。
struct WebsiteSourceMaterials {
    let sources: [WebsiteSource]

    init(_ sources: [WebsiteSource], sourceID: String?) {
        if let sourceID, let source = sources.first(where: { $0.record.id == sourceID }) {
            self.sources = [source]
        } else {
            self.sources = sources
        }
    }

    struct Entry<Item: Identifiable>: Identifiable {
        let source: WebsiteSource
        let item: Item
        var id: ID { ID(source: source.record.id, item: item.id) }

        struct ID: Hashable {
            let source: String
            let item: Item.ID
        }
    }

    func texts(_ query: String) -> [WebsiteDrawerCatalog.Section<Entry<SourceText>>] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // 多个来源有同角色同文字时只列一次（保留较新的来源）。
        var seen = Set<String>()
        let matches = entries(\.texts).filter {
            key.isEmpty || $0.item.text.localizedStandardContains(key) || $0.item.href.localizedStandardContains(key)
        }.filter { seen.insert($0.item.role.rawValue + "\u{1}" + $0.item.text).inserted }
        let groups = Dictionary(grouping: matches, by: \.item.role)
        return SourceText.Role.allCases.compactMap { role in
            groups[role].map { .init(title: role.title, entries: $0) }
        }
    }

    var icons: [Entry<SourceIcon>] { entries(\.icons) }
    var images: [Entry<SourceImage>] { entries(\.images) }
    var palettes: [WebsiteSource] { sources.filter { !$0.kit.colors.isEmpty } }

    private func entries<Item: Identifiable>(_ key: KeyPath<WebsiteSourceKit, [Item]>) -> [Entry<Item>] {
        sources.flatMap { source in source.kit[keyPath: key].map { Entry(source: source, item: $0) } }
    }
}

enum WebsitePaletteMatch {
    static func rgb(_ hex: String) -> UInt32? {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(hex.dropFirst(), radix: 16)
    }

    /// 每种来源色到风格色板最近色的 RGB 欧氏距离，再按来源色占比取加权平均。
    /// 内置风格没有 palette 时使用代表色；完全同分时保持风格库顺序。
    static func nearest(to colors: [SourceColor], in styles: [SiteStyle] = SiteStyles.all) -> [SiteStyle] {
        let samples = colors.compactMap { color in rgb(color.hex).map { ($0, color.share) } }
        guard !samples.isEmpty else { return [] }
        let weights = samples.map { $0.1.isFinite ? max(0, min(1, $0.1)) : 0 }
        let sum = weights.reduce(0, +)
        let ranked = styles.enumerated().compactMap { index, style -> (Int, SiteStyle, Double)? in
            let palette = (style.palette.map { Array($0.values) } ?? []).compactMap(rgb)
            let target = palette.isEmpty ? style.colors.compactMap(rgb) : palette
            guard !target.isEmpty else { return nil }
            let score = zip(samples, weights).reduce(0.0) { total, pair in
                let (sample, weight) = pair
                let distance = target.map { Self.distance(sample.0, $0) }.min() ?? 0
                return total + distance * (sum == 0 ? 1 : weight)
            } / (sum == 0 ? Double(samples.count) : sum)
            return (index, style, score)
        }
        return ranked.sorted { ($0.2, $0.0) < ($1.2, $1.0) }.prefix(3).map { $0.1 }
    }

    private static func distance(_ a: UInt32, _ b: UInt32) -> Double {
        let squared = [16, 8, 0].reduce(0.0) { total, shift in
            let delta = Double((a >> shift) & 255) - Double((b >> shift) & 255)
            return total + delta * delta
        }
        return squared.squareRoot()
    }
}
