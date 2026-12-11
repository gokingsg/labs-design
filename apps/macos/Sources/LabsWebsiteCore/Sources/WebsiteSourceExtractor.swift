import Foundation

/// 从匿名抓取的桌面图层中提取可重复使用的素材；不访问网页或磁盘。
public struct WebsiteSourceExtractor: WebsiteSourceExtracting {
    public init() {}

    public func extract(figmaImport: Data) throws -> WebsiteSourceExtraction {
        try Task.checkCancellation()
        let document: WebsiteCaptureDocument
        do { document = try JSONDecoder().decode(WebsiteCaptureDocument.self, from: figmaImport) }
        catch { throw InvalidSource(message: "无法读取网页的桌面图层。") }
        guard document.format == "labs-figma-capture/1" else {
            throw InvalidSource(message: "不支持此网页图层格式。")
        }
        var run = ExtractionRun(assets: document.pc.assets ?? [:])
        if let root = document.pc.dom.root { try run.visitPage(root) }
        return try run.result(title: document.title ?? "")
    }

    private struct InvalidSource: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}

private struct ExtractionRun {
    typealias Node = WebsiteCaptureNode
    typealias Rect = WebsiteCaptureRect

    private struct TextKey: Hashable { let role: SourceText.Role; let text: String }
    private struct TextContext {
        var heading: Int?
        var inNavigation = false
        var button = false
        var link: Node?
        var opacity = 1.0
    }
    private struct PendingText {
        var run: WebsiteCaptureTextRun
        let context: TextContext
        let segment: Int?
    }

    let assets: [String: WebsiteCaptureDocument.View.Asset]
    private var kit = WebsiteSourceKit()
    private var textIDs: [TextKey: String] = [:]
    private var media = WebsiteCaptureMedia()
    private var palette = WebsiteCapturePalette()
    private var segments: [WebsiteCaptureSection] = []
    private var segmentIndices: [ObjectIdentifier: Int] = [:]
    private var truncated = false

    mutating func visitPage(_ root: Node) throws {
        let nodes = WebsiteCaptureSection.candidates(in: root)
        truncated = nodes.count > WebsiteSourceLimits.sections
        for node in nodes.prefix(WebsiteSourceLimits.sections) {
            segmentIndices[ObjectIdentifier(node)] = segments.count
            segments.append(.init(node: node))
        }
        var text: PendingText?
        try visit(root, context: .init(), segment: nil, text: &text, inControl: false)
        flushText(&text)
    }

    private mutating func visit(_ node: Node, context parent: TextContext, segment: Int?,
                                text: inout PendingText?, inControl: Bool) throws {
        try Task.checkCancellation()
        var context = parent
        context.heading = node.headingLevel ?? context.heading
        context.inNavigation = context.inNavigation || node.kind == "nav" || node.kind == "header"
        context.button = context.button || node.kind == "button"
        if node.kind == "a" { context.link = node }
        context.opacity *= min(1, max(0, node.styles?.opacity ?? 1))
        let index = segmentIndices[ObjectIdentifier(node)] ?? segment
        let background = node.styles?.background?.visible(opacity: context.opacity)
        if let index, segment == nil { segments[index].background = background?.hex }

        let area = min(1440, max(0, min(1440, node.box.right) - max(0, node.box.x))) * max(0, node.box.h)
        if node.type == "element", let background, area > 0 {
            // 近似：累加视口内的有色盒子，父子重叠不做裁切或合成。
            palette.backgrounds[background, default: 0] += area
            if node.kind == "button", background.isAccent { palette.accent[background, default: 0] += area }
        }
        for (side, border) in node.styles?.borders?.sorted(by: { $0.key < $1.key }) ?? [] {
            if let border, let color = border.color?.visible(opacity: context.opacity) {
                let length = side == "top" || side == "bottom" ? node.box.w : node.box.h
                let weight = max(0, length) * max(0, border.w ?? 1)
                if weight > 0 { palette.borders[color, default: 0] += weight }
            }
        }

        if node.type == "text" {
            let line = (node.text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !line.isEmpty {
                if let color = node.styles?.color?.visible(opacity: context.opacity), Self.isCopy(line) {
                    palette.text[color, default: 0] += Double(line.count)
                    if context.link != nil, color.isAccent { palette.accent[color, default: 0] += Double(line.count) }
                }
                if let pending = text, pending.segment != index { flushText(&text) }
                if text == nil { text = .init(run: .init(line, node: node), context: context, segment: index) }
                else { text?.run.append(line, node: node) }
            } else if !inControl { flushText(&text) }
        }
        for occurrence in try media.visit(node, assets: assets) {
            if let index { segments[index].addMedia(occurrence) }
        }
        let isControl = node.type == "element" && (node.kind == "a" || node.kind == "button")
        if inControl && !isControl {
            // 链接与按钮的标签可能由不同样式的嵌套元素组成，以同一个控件为边界。
            for child in node.readingChildren {
                try visit(child, context: context, segment: index, text: &text, inControl: true)
            }
        } else {
            if isControl { flushText(&text) }
            var childrenText: PendingText?
            for child in node.readingChildren {
                if !isControl, let pending = childrenText,
                   node.type != "element" || !pending.run.canAppendLine(child) {
                    flushText(&childrenText)
                }
                try visit(child, context: context, segment: index, text: &childrenText, inControl: isControl)
            }
            flushText(&childrenText)
        }
    }

    private static func isCopy(_ text: String) -> Bool {
        text.contains { $0.isLetter || $0.isNumber } && (text.count >= 2 || text.allSatisfy(\.isNumber))
    }

    private mutating func flushText(_ pending: inout PendingText?) {
        guard let group = pending else { return }
        pending = nil
        let text = group.run.text, node = group.run.first, box = group.run.box
        let context = group.context, segment = group.segment
        guard Self.isCopy(text) else { return }
        let length = text.count
        let fontSize = node.styles?.fontSize ?? 16
        let weight = node.styles?.fontWeight?.lowercased() ?? ""
        let bold = weight == "bold" || weight == "bolder" || (Double(weight) ?? 0) >= 700
        let buttonLink = context.link.map { Self.looksLikeButton($0, text: box, length: length, opacity: context.opacity) } ?? false
        let role: SourceText.Role
        let level: Int?
        if let explicit = context.heading {
            (role, level) = (.heading, explicit)
        } else if context.button || buttonLink {
            (role, level) = (.button, nil)
        } else if context.link != nil {
            (role, level) = (context.inNavigation ? .navigation : .link, nil)
        } else if fontSize >= 28 && bold {
            (role, level) = (.heading, 2)
        } else {
            (role, level) = (fontSize < 13 ? .caption : .body, nil)
        }

        if buttonLink, let link = context.link, let color = link.styles?.background?.visible(opacity: context.opacity), color.isAccent {
            palette.accent[color, default: 0] += max(1, box.area)
        }
        if let segment, context.inNavigation, context.link != nil { segments[segment].hasNavigationLink = true }

        let key = TextKey(role: role, text: text)
        let id: String
        if let existing = textIDs[key] { id = existing }
        else {
            guard kit.texts.count < WebsiteSourceLimits.texts else { truncated = true; return }
            id = "txt_\(kit.texts.count + 1)"
            textIDs[key] = id
            let display = length > WebsiteSourceLimits.textLength ? String(text.prefix(WebsiteSourceLimits.textLength - 1)) + "…" : text
            kit.texts.append(.init(id: id, role: role, level: level, text: display))
        }
        if let segment {
            segments[segment].addText(id, role: role, level: level, fontSize: fontSize, box: box,
                                      weight: Double(length))
        }
    }

    private static func looksLikeButton(_ link: Node, text: Rect, length: Int, opacity: Double) -> Bool {
        guard length <= 32, link.styles?.background?.visible(opacity: opacity) != nil else { return false }
        let declared = link.layout?.padding ?? link.styles?.padding ?? [:]
        let paint = link.styles?.backgroundPaint ?? [:]
        let measuredPadding = link.box.area > 0 && text.area > 0 && link.box.w - text.w >= 8 && link.box.h - text.h >= 4
        return measuredPadding || declared.values.contains { $0 >= 2 }
            || ["top", "bottom", "left", "right"].contains {
                let value = paint["padding-" + $0] ?? ""
                return (Double(value.hasSuffix("px") ? String(value.dropLast(2)) : value) ?? 0) >= 2
            }
    }

    mutating func result(title: String) throws -> WebsiteSourceExtraction {
        try Task.checkCancellation()
        kit.images = media.images; kit.icons = media.icons; kit.colors = palette.colors()
        kit.sections = try WebsiteCaptureSection.finish(segments)
        var warnings: [String] = []
        if media.missing > 0 { warnings.append("有 \(media.missing) 张图片没有数据，已跳过。") }
        if media.unsupported > 0 { warnings.append("有 \(media.unsupported) 张图片的格式不受支持，已跳过。") }
        if kit.texts.count < 3 { warnings.append("页面文字很少，可能只抓到登录页或空白页。") }
        if truncated || media.truncated { warnings.append("网页素材或分段达到数量上限，已保留页面靠前的内容。") }
        return .init(title: title, kit: kit, files: media.files, warnings: warnings)
    }
}
