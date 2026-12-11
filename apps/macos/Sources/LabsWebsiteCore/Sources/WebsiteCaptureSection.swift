import Foundation

struct WebsiteCaptureSection {
    typealias Node = WebsiteCaptureNode
    typealias Rect = WebsiteCaptureRect

    let node: Node
    var background: String?
    var hasNavigationLink = false
    private var headings: [String] = [], texts: [String] = [], buttons: [String] = [], links: [String] = []
    private var images: [String] = [], icons: [String] = []
    private var seen: Set<String> = []
    private var hasLargeHeading = false
    private var textBox = Rect.zero
    private var weightedX: Double = 0, textWeight: Double = 0
    private var largestImage = Rect.zero

    init(node: Node) { self.node = node }

    mutating func addText(_ id: String, role: SourceText.Role, level: Int?, fontSize: Double, box: Rect, weight: Double) {
        if role == .heading && (level == 1 || fontSize >= 28) { hasLargeHeading = true }
        if box.area > 0 {
            textBox = textBox.union(box)
            weightedX += box.centerX * weight; textWeight += weight
        }
        guard seen.insert(id).inserted else { return }
        switch role {
        case .heading: headings.append(id)
        case .body, .caption: texts.append(id)
        case .button: buttons.append(id)
        case .link, .navigation: links.append(id)
        }
    }

    mutating func addMedia(_ item: WebsiteCaptureMedia.Occurrence) {
        if !item.isIcon && item.box.area > largestImage.area { largestImage = item.box }
        guard seen.insert(item.id).inserted else { return }
        if item.isIcon { icons.append(item.id) } else { images.append(item.id) }
    }

    private var align: String {
        guard textWeight > 0, node.box.w > 0 else { return "leading" }
        let position = (weightedX / textWeight - node.box.x) / node.box.w
        if position < 0.35 { return "leading" }
        if position > 0.65 { return "trailing" }
        return "center"
    }

    private var mediaSide: String {
        guard largestImage.area > 0, textBox.area > 0,
              largestImage.verticalOverlap(textBox) >= min(largestImage.h, textBox.h) * 0.25 else { return "" }
        if largestImage.right <= textBox.x + 8 { return "start" }
        if largestImage.x >= textBox.right - 8 { return "end" }
        return ""
    }

    static func candidates(in root: Node) -> [Node] {
        func visibleBlocks(_ parent: Node) -> [Node] {
            parent.descendants.filter { ($0.type == "element" || $0.type == "transform") && $0.box.h >= 40 && $0.box.w > 0 }
        }
        let semantic = ["header", "nav", "section", "main", "footer", "article"]
        func unwrap(_ node: Node, allowWrapper: Bool) -> [Node] {
            let children = visibleBlocks(node)
            guard !children.isEmpty else { return [node] }
            if node.kind == "main" { return children }
            guard allowWrapper, !semantic.contains(node.kind) else { return [node] }
            let sorted = children.sorted { $0.box.y < $1.box.y }
            let vertical = zip(sorted, sorted.dropFirst()).allSatisfy { $0.box.bottom <= $1.box.y + 12 }
            let containsLandmark = children.contains { semantic.contains($0.kind) }
            let genericWrapper = children.count >= 2 && vertical && children.allSatisfy { $0.box.w >= node.box.w * 0.65 }
            if containsLandmark || genericWrapper { return children.flatMap { unwrap($0, allowWrapper: false) } }
            return [node]
        }
        let children = visibleBlocks(root)
        let blocks: [Node]
        if root.kind == "body", !children.isEmpty { blocks = children.flatMap { unwrap($0, allowWrapper: true) } }
        else if root.kind == "main" { blocks = unwrap(root, allowWrapper: false) }
        else { blocks = root.box.h >= 40 && root.box.w > 0 ? [root] : [] }
        return blocks.enumerated().sorted {
            if $0.element.box.y != $1.element.box.y { return $0.element.box.y < $1.element.box.y }
            if $0.element.box.x != $1.element.box.x { return $0.element.box.x < $1.element.box.x }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    static func finish(_ sections: [Self]) throws -> [SourceSection] {
        let bottom = sections.map { $0.node.box.bottom }.max() ?? 0
        var firstContent = true, navigationBottom: Double?
        return try sections.enumerated().map { index, section in
            try Task.checkCancellation()
            let box = section.node.box
            let hint: SourceSection.Hint
            if firstContent && box.y <= 240 && section.hasNavigationLink {
                hint = .navigation; navigationBottom = max(navigationBottom ?? 0, box.bottom)
            } else if section.node.kind == "footer" && box.bottom >= bottom - 80 {
                hint = .footer; firstContent = false
            } else {
                let followsTop = navigationBottom.map { box.y - $0 <= 180 } ?? (box.y <= 240)
                hint = firstContent && followsTop && box.h >= 220 && section.hasLargeHeading ? .hero : .content
                firstContent = false
            }
            return SourceSection(index: index, tag: section.node.kind, hint: hint, top: box.y, height: box.h,
                background: section.background, headings: section.headings, texts: section.texts, buttons: section.buttons,
                links: section.links, images: section.images, icons: section.icons, repeats: try repeats(in: section.node),
                align: section.align, mediaSide: section.mediaSide)
        }
    }

    private static func repeats(in node: Node) throws -> [Int] {
        try Task.checkCancellation()
        struct Row { let first: Rect; var last: Rect; var count = 1 }
        // 结构取标签及两层后代。文字与图片内容本身不参与比较。
        func signature(_ node: Node, depth: Int) -> String {
            guard depth > 0, !node.descendants.isEmpty else { return node.kind }
            return node.kind + "(" + node.descendants.map { signature($0, depth: depth - 1) }.joined(separator: ",") + ")"
        }
        var rows: [String: [Row]] = [:]
        let children = node.readingChildren
        let candidates = children.filter { $0.type == "element" && $0.box.w >= 32 && $0.box.h >= 24 }.sorted {
            $0.box.x != $1.box.x ? $0.box.x < $1.box.x : $0.box.y < $1.box.y
        }
        for child in candidates {
            let box = child.box, key = signature(child, depth: 2)
            let index = rows[key]?.lastIndex {
                $0.last.right <= box.x + 4 && box.verticalOverlap($0.first) >= min(box.h, $0.first.h) * 0.5
                    && abs($0.first.w - box.w) <= max($0.first.w, box.w) * 0.2
            }
            if let index {
                rows[key]?[index].count += 1; rows[key]?[index].last = box
            } else { rows[key, default: []].append(.init(first: box, last: box)) }
        }
        let groups = rows.values.flatMap { $0 }.filter { $0.count >= 2 }.sorted {
            if $0.first.y != $1.first.y { return $0.first.y < $1.first.y }
            if $0.first.x != $1.first.x { return $0.first.x < $1.first.x }
            return $0.count > $1.count
        }
        return groups.map(\.count) + (try children.flatMap { try repeats(in: $0) })
    }
}
