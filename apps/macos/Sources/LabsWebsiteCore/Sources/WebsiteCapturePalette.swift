import Foundation

struct WebsiteCaptureRGB: Hashable {
    struct Paint: Decodable {
        let r: Int, g: Int, b: Int
        let a: Double?
        func visible(opacity: Double) -> WebsiteCaptureRGB? {
            guard (a ?? 1) * opacity >= 0.5, (0...255).contains(r), (0...255).contains(g), (0...255).contains(b) else { return nil }
            return .init(r: r, g: g, b: b)
        }
    }

    let r: Int, g: Int, b: Int
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    var lightness: Double { 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b) }
    var isAccent: Bool {
        let high = max(r, g, b), low = min(r, g, b)
        return high - low >= 28 && Double(high - low) / Double(high) >= 0.22
    }

    func distanceSquared(to other: Self) -> Int {
        let dr = r - other.r, dg = g - other.g, db = b - other.b
        return dr * dr + dg * dg + db * db
    }
}

struct WebsiteCapturePalette {
    typealias Swatch = (color: WebsiteCaptureRGB, weight: Double)
    var backgrounds: [WebsiteCaptureRGB: Double] = [:]
    var text: [WebsiteCaptureRGB: Double] = [:]
    var accent: [WebsiteCaptureRGB: Double] = [:]
    var borders: [WebsiteCaptureRGB: Double] = [:]

    func colors() -> [SourceColor] {
        let backgrounds = Self.merged(backgrounds)
        let roles: [(SourceColor.Role, [Swatch])] = [
            (.background, Array(backgrounds.prefix(1))),
            (.surface, backgrounds.dropFirst().filter { $0.color.lightness >= 55 }),
            (.text, Array(Self.merged(text).prefix(1))),
            (.accent, Self.merged(accent)),
            (.border, Self.merged(borders)),
        ]
        // 轮流给每个角色留下名额，再在最终保留的同角色色块内归一化。
        var retained = roles.map { _ in [Swatch]() }
        var total = 0
        for rank in 0..<WebsiteSourceLimits.colors {
            for i in roles.indices where total < WebsiteSourceLimits.colors && rank < roles[i].1.count {
                retained[i].append(roles[i].1[rank]); total += 1
            }
        }
        return roles.indices.flatMap { index -> [SourceColor] in
            let weight = retained[index].reduce(0) { $0 + $1.weight }
            return retained[index].map { SourceColor(hex: $0.color.hex, role: roles[index].0, share: $0.weight / weight) }
        }
    }

    private static func merged(_ histogram: [WebsiteCaptureRGB: Double]) -> [Swatch] {
        // 最常见的精确色作为代表；只比较相邻 RGB 网格，避免色数多时两两比较。
        let radius = 8
        func cell(_ color: WebsiteCaptureRGB) -> SIMD3<Int> { .init(color.r / radius, color.g / radius, color.b / radius) }
        var cells: [SIMD3<Int>: [Int]] = [:]
        var merged: [Swatch] = []
        let sorted = histogram.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.hex < $1.key.hex }
        for (color, weight) in sorted {
            let c = cell(color)
            var closest: Int?, best = radius * radius + 1
            for dx in -1...1 { for dy in -1...1 { for dz in -1...1 {
                for index in cells[c &+ SIMD3(dx, dy, dz)] ?? [] {
                    let distance = color.distanceSquared(to: merged[index].color)
                    if distance < best { closest = index; best = distance }
                }
            } } }
            if let closest { merged[closest].weight += weight }
            else {
                cells[c, default: []].append(merged.count)
                merged.append((color, weight))
            }
        }
        return merged.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.color.hex < $1.color.hex }
    }
}
