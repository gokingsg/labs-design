import Foundation
import LabsWebsiteCore

// 只序列化已约束的 CSS 值，不将风格数据作为可执行的样式表片段。
enum StyleTokens {
    static func declarations(_ style: SiteStyle, appearance: WebsiteAppearance? = nil) -> String {
        let typography = style.typography
        func color(_ key: String, _ index: Int, _ fallback: String) -> String {
            let representative = style.colors.indices.contains(index) ? hex(style.colors[index]) : nil
            return hex(style.palette?[key]) ?? representative ?? fallback
        }
        let ink = color("text", 0, "#222320")
        let subtle = color("textSecondary", 1, "#62655c")
        let line = color("border", 2, "#d7d9d0")
        let paper = color("background", 3, "#f6f6f1")
        let accent = hex(appearance?.accent) ?? hex(style.palette?["primary"]) ?? subtle
        let primaryText = hex(style.palette?["primaryText"])
        let inverse = luminance(ink) < 0.15 ? ink : "#222320"
        let h1 = appearance?.titleSize.map { Double(min(108, max(32, $0))) } ?? max(number(typography?.h1, 24, in: 1...100) * 2.4, 44)
        let h2 = appearance?.titleSize != nil ? max(24, h1 * 0.64) : max(number(typography?.h2, 20, in: 1...100) * 1.8, 30)
        let body = appearance?.bodySize.map { Double(min(24, max(14, $0))) } ?? max(number(typography?.body, 16, in: 1...48), 16)
        let family = font(typography?.family)
        let space = appearance?.spacing.map { Double(min(32, max(10, $0))) } ?? number(second(typography?.spacing), 16, in: 12...24)
        let tokens: [(String, String)] = [
            ("ink", ink), ("subtle", subtle), ("line", line), ("paper", paper),
            ("surface", hex(style.palette?["surface"]) ?? paper),
            ("muted", hex(style.palette?["surfaceMuted"]) ?? "color-mix(in srgb, \(line) 36%, \(paper))"),
            ("inverse", inverse), ("on-inverse", foreground(on: inverse, preferred: paper)),
            ("accent", accent), ("on-accent", foreground(on: accent, preferred: primaryText)),
            ("font-body", family ?? systemFonts),
            ("font-title", appearance?.serif == true ? "Georgia, Songti SC, serif" : font(typography?.titleFamily) ?? family ?? systemFonts),
            ("h1", px(h1)), ("h2", px(h2)), ("h3", px(max(h2 * 0.66, 20))),
            ("h1-mobile", px(min(52, max(h1 * 0.72, 32)))), ("h2-mobile", px(max(h2 * 0.8, 24))),
            ("body", px(body)),
            ("body-weight", String(weight(typography?.bodyWeight, 400))),
            ("title-weight", String(weight(typography?.headingWeight, 700))),
            ("leading", decimal(number(typography?.lineHeight, 1.6, in: 1.3...2))),
            ("space", px(space)),
            ("radius", px(number(second(typography?.radii), 12, in: 0...1000))),
            ("button-radius", px(number(typography?.buttonRadius, 8, in: 0...1000))),
        ]
        return tokens.map { "  --\($0.0): \($0.1);" }.joined(separator: "\n")
    }

    private static let systemFonts = #"-apple-system, "PingFang SC", "Helvetica Neue", sans-serif"#

    private static func font(_ raw: String?) -> String? {
        guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" }) else { return nil }
        return "\"\(name)\", \(systemFonts)"
    }

    private static func hex(_ value: String?) -> String? {
        guard let value, value.utf8.count == 7, value.utf8.first == 35,
              value.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        return value
    }

    private static func luminance(_ hex: String) -> Double {
        let rgb = Int(hex.dropFirst(), radix: 16) ?? 0
        func channel(_ shift: Int) -> Double {
            let s = Double((rgb >> shift) & 255) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    private static func foreground(on background: String, preferred: String?) -> String {
        let bg = luminance(background) + 0.05
        if let preferred {
            let fg = luminance(preferred) + 0.05
            if max(bg, fg) / min(bg, fg) >= 4.5 { return preferred }
        }
        return 1.05 / bg >= bg / 0.05 ? "#ffffff" : "#000000"
    }

    private static func second(_ values: [Double]?) -> Double? {
        values.flatMap { $0.count >= 2 ? $0[1] : nil }
    }

    private static func number(_ value: Double?, _ fallback: Double, in range: ClosedRange<Double>) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private static func weight(_ value: Int?, _ fallback: Int) -> Int { min(max(value ?? fallback, 100), 900) }
    private static func decimal(_ value: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) }
    private static func px(_ value: Double) -> String { decimal(value) + "px" }
}
