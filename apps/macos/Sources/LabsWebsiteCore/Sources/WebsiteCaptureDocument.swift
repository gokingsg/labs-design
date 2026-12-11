import Foundation

// 只建模提取所需的序列化字段。旋转包装层和其他未知节点仍可遍历其子节点。
struct WebsiteCaptureDocument: Decodable {
    struct View: Decodable {
        struct DOM: Decodable { let root: WebsiteCaptureNode? }
        struct Asset: Decodable { let mime: String?; let data: String? }
        let dom: DOM
        let assets: [String: Asset]?
    }
    let format: String
    let title: String?
    let pc: View

    private enum Keys: String, CodingKey { case format, title, views, pc }
    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Keys.self)
        format = try root.decode(String.self, forKey: .format)
        title = try root.decodeIfPresent(String.self, forKey: .title)
        let views = try root.nestedContainer(keyedBy: Keys.self, forKey: .views)
        pc = try views.decode(View.self, forKey: .pc) // 只解码桌面，忽略其它宽度。
    }
}

final class WebsiteCaptureNode: Decodable {
    struct Styles: Decodable {
        struct Border: Decodable { let w: Double?; let color: WebsiteCaptureRGB.Paint? }
        struct Snapshot: Decodable { let file: String?; let w: Double?; let h: Double? }
        let background: WebsiteCaptureRGB.Paint?
        let color: WebsiteCaptureRGB.Paint?
        let opacity: Double?
        let fontSize: Double?
        let fontWeight: String?
        let borders: [String: Border?]?
        let padding: [String: Double]?
        let backgroundPaint: [String: String]?
        let bgImage: String?
        let bgSnapshot: [Snapshot]?

        private enum Keys: String, CodingKey {
            case background, color, opacity, fontSize, fontWeight, borders, padding, backgroundPaint, bgImage, bgSnapshot
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            background = try? c.decode(WebsiteCaptureRGB.Paint.self, forKey: .background)
            color = try? c.decode(WebsiteCaptureRGB.Paint.self, forKey: .color)
            opacity = try? c.decode(Double.self, forKey: .opacity)
            fontSize = try? c.decode(Double.self, forKey: .fontSize)
            fontWeight = (try? c.decode(String.self, forKey: .fontWeight))
                ?? (try? c.decode(Double.self, forKey: .fontWeight)).map { String($0) }
            borders = try? c.decode([String: Border?].self, forKey: .borders)
            padding = try? c.decode([String: Double].self, forKey: .padding)
            backgroundPaint = try? c.decode([String: String].self, forKey: .backgroundPaint)
            bgImage = try? c.decode(String.self, forKey: .bgImage)
            bgSnapshot = try? c.decode([Snapshot].self, forKey: .bgSnapshot)
        }
    }
    struct Layout: Decodable { let padding: [String: Double]? }

    let type: String
    let tag: String?
    let name: String?
    let rect: WebsiteCaptureRect?
    let styles: Styles?
    let layout: Layout?
    let text: String?
    let svg: String?
    let src: String?
    let children: [WebsiteCaptureNode]?

    var kind: String { tag?.lowercased() ?? (type == "image" ? "img" : type) }
    var box: WebsiteCaptureRect { rect ?? .zero }
    var descendants: [WebsiteCaptureNode] { children ?? [] }
    var readingChildren: [WebsiteCaptureNode] {
        descendants.enumerated().sorted {
            // 接近同一行时从左到右；无尺寸的透明容器保持 DOM 次序并使用后代定位。
            let a = $0.element.position, b = $1.element.position
            let rowA = floor(a.y / 8), rowB = floor(b.y / 8)
            if rowA != rowB { return rowA < rowB }
            if a.x != b.x { return a.x < b.x }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    private var position: WebsiteCaptureRect {
        box.area > 0 ? box : descendants.first?.position ?? box
    }

    var label: String {
        let name = name ?? ""
        let label: String
        if name.hasPrefix("img ") { label = String(name.dropFirst(4)) }
        else if let separator = name.firstIndex(where: { $0 == "#" || $0 == "." }) {
            label = String(name[name.index(after: separator)...])
        } else { label = name }
        let cleaned = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return ["img", "svg", "icon", "image", "element", "div"].contains(cleaned.lowercased()) ? "" : cleaned
    }

    var headingLevel: Int? {
        guard kind.count == 2, kind.first == "h", let level = kind.last?.wholeNumberValue, (1...6).contains(level) else { return nil }
        return level
    }
}

struct WebsiteCaptureRect: Decodable {
    let x: Double, y: Double, w: Double, h: Double
    static let zero = Self(x: 0, y: 0, w: 0, h: 0)
    var right: Double { x + w }
    var bottom: Double { y + h }
    var centerX: Double { x + w / 2 }
    var area: Double { w > 0 && h > 0 ? w * h : 0 }

    func union(_ other: Self) -> Self {
        guard area > 0 else { return other }
        guard other.area > 0 else { return self }
        let x = min(x, other.x), y = min(y, other.y)
        return .init(x: x, y: y, w: max(right, other.right) - x, h: max(bottom, other.bottom) - y)
    }

    func verticalOverlap(_ other: Self) -> Double { max(0, min(bottom, other.bottom) - max(y, other.y)) }
}
