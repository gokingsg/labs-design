import Foundation

/// 抓取图层用渲染行描述文字；这里把同一父节点中的行还原成可复用的文案。
struct WebsiteCaptureTextRun {
    typealias Node = WebsiteCaptureNode
    let first: Node
    private var last: Node
    private var alignments = Alignment.all
    private(set) var box: WebsiteCaptureRect
    private(set) var text: String

    private struct Alignment: OptionSet {
        let rawValue: Int
        static let left = Self(rawValue: 1)
        static let center = Self(rawValue: 2)
        static let all: Self = [.left, .center]
    }

    init(_ text: String, node: Node) {
        first = node; last = node; box = node.box; self.text = text
    }

    func canAppendLine(_ node: Node) -> Bool {
        guard node.type == "text", node.box.area > 0, last.box.area > 0 else { return false }
        let size = first.styles?.fontSize ?? 16
        guard size > 0, abs((node.styles?.fontSize ?? 16) - size) <= 0.5,
              abs(Self.weight(node) - Self.weight(first)) <= 25,
              Self.similarColor(node.styles?.color, first.styles?.color) else { return false }
        let gap = node.box.y - last.box.bottom
        // 字形盒可能稍高于行高，允许轻微重叠，但不能是同一行的并排片段。
        return startsNewLine(node) && gap >= -size * 0.3 && gap <= size * 1.6
            && !alignments.intersection(alignment(of: node)).isEmpty
    }

    mutating func append(_ line: String, node: Node) {
        alignments.formIntersection(alignment(of: node))
        if let end = text.last, let start = line.first {
            if startsNewLine(node), (end == "-" || end == "‐" || end == "\u{00AD}"),
               let previous = text.dropLast().last, Self.isLatin(previous), Self.isLatin(start) {
                text.removeLast()
            } else if !Self.isCJK(end) || !Self.isCJK(start) {
                text.append(" ")
            }
        }
        text.append(line)
        last = node
        box = box.union(node.box)
    }

    private func startsNewLine(_ node: Node) -> Bool {
        node.box.y - last.box.y >= max(1, (last.styles?.fontSize ?? 16) * 0.6)
    }

    private func alignment(of node: Node) -> Alignment {
        let tolerance = max(2, (first.styles?.fontSize ?? 16) * 0.2)
        var result: Alignment = []
        if abs(first.box.x - node.box.x) <= tolerance { result.insert(.left) }
        if abs(first.box.centerX - node.box.centerX) <= tolerance { result.insert(.center) }
        return result
    }

    private static func weight(_ node: Node) -> Double {
        switch node.styles?.fontWeight?.lowercased() {
        case "bold", "bolder": return 700
        case let value?: return Double(value) ?? 400
        case nil: return 400
        }
    }

    private static func similarColor(_ a: WebsiteCaptureRGB.Paint?, _ b: WebsiteCaptureRGB.Paint?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?):
            return abs(Double(a.r) - Double(b.r)) <= 4 && abs(Double(a.g) - Double(b.g)) <= 4
                && abs(Double(a.b) - Double(b.b)) <= 4 && abs((a.a ?? 1) - (b.a ?? 1)) <= 0.05
        default: return false
        }
    }

    private static func isLatin(_ character: Character) -> Bool {
        String(character).range(of: #"^\p{Latin}"#, options: .regularExpression) != nil
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        // 汉字（含扩展与兼容区）、假名、注音、韩文与常用的东亚标点。
        case 0x2E80...0x2FDF, 0x3000...0x30FF, 0x3100...0x312F, 0x31A0...0x31BF, 0x31F0...0x31FF,
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F, 0x30000...0x323AF,
             0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xFF01...0xFF60, 0xFF61...0xFFDC:
            return true
        default: return false
        }
    }
}
