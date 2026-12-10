import Foundation
import LabsGraphCore

/// 附加端口（ExtraPorts）收到的文字与图片，由各执行器并入自己的提示和参考图（负责人决定 2026-12-10）。
public struct ExtraInputs: Equatable {
    public var texts: [String] = []
    public var images: [JSONValue] = []

    public init(_ inputs: [String: [PortInput]]) {
        let ports = inputs.keys.compactMap { name in ExtraPorts.index(name).map { (name, $0) } }.sorted { $0.1 < $1.1 }
        for (name, _) in ports {
            for input in inputs[name] ?? [] { collect(input.value) }
        }
    }

    private mutating func collect(_ value: JSONValue) {
        if let items = value.arrayValue { items.forEach { collect($0) }; return }
        if let text = value.stringValue {
            if text.hasPrefix("data:image/") || (!text.contains("\n") && Self.looksLikeImagePath(text)) { images.append(value) }
            else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { texts.append(text) }
            return
        }
        if value.objectValue != nil { images.append(value) }
    }

    private static func looksLikeImagePath(_ text: String) -> Bool {
        let lower = text.lowercased()
        return [".png", ".jpg", ".jpeg", ".webp"].contains { lower.hasSuffix($0) } && (text.hasPrefix("/") || text.hasPrefix("file://"))
    }

    /// 各节点用得上哪类附加内容：文字并入提示，图片并入参考图；工作流没有对应输入的写进说明。
    public static let usage: [String: (text: Bool, images: Bool)] = [
        "M1": (true, true), "M2": (true, false), "M2.finish": (true, false),
        "image.separate": (false, false), "image.fusion": (true, false), "image.vectorize": (false, false),
        "design.rationale": (true, false), "design.presentation": (true, true),
        "design.slideStyle": (true, true), "design.slideStyleAuto": (true, true),
    ]

    public var isEmpty: Bool { texts.isEmpty && images.isEmpty }
    public var text: String { texts.joined(separator: "\n\n") }

    /// 把附加文字接在节点自己的提示后面。
    public func appending(to base: String) -> String {
        guard !texts.isEmpty else { return base }
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? text : trimmed + "\n\n附加要求：\n" + text
    }

    /// 节点用不上的附加内容：写进结果说明，不静默丢弃。
    public func ignoredNote(usesText: Bool, usesImages: Bool) -> String? {
        var parts: [String] = []
        if !usesText, !texts.isEmpty { parts.append("文字") }
        if !usesImages, !images.isEmpty { parts.append("图片") }
        return parts.isEmpty ? nil : "附加端口的\(parts.joined(separator: "和"))未使用：此节点不接收这类输入。"
    }
}

extension NodeOutput {
    /// 在说明末尾补一句附加端口的提示。
    func noting(_ note: String?) -> NodeOutput {
        guard let note else { return self }
        var copy = self
        copy.notes = [notes, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        return copy
    }
}
