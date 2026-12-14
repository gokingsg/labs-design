import LabsWebsiteCore
import SwiftUI

struct WebsiteContentField: Equatable, Identifiable {
    enum Key: Hashable { case title, text, meta, href, asset, alt }
    let id: Key
    let title: String
    let limit: Int
    var multiline = false

    func problem(_ value: String) -> String? {
        if value.count > limit { return "不能超过 \(limit) 字。" }
        if id == .href, !value.isEmpty, !WebsiteValidation.isValidHref(value) {
            return "链接格式不正确。支持 http、https、mailto、tel 或 # 页内锚点。"
        }
        return nil
    }

    static func element(_ kind: LabsWebsiteCore.ElementKind) -> [Self] {
        switch kind {
        case .eyebrow, .heading: [Self(id: .text, title: kind.title, limit: WebsiteLimits.headingLength)]
        case .text: [Self(id: .text, title: kind.title, limit: WebsiteLimits.textLength, multiline: true)]
        case .button: [Self(id: .text, title: "按钮文字", limit: WebsiteLimits.labelLength), href]
        case .image: [image, Self(id: .alt, title: "替代文字", limit: WebsiteLimits.altLength)]
        case .items, .links, .divider: []
        }
    }

    static func item(_ kind: LabsWebsiteCore.ElementKind, display: ItemsDisplay?) -> [Self] {
        if kind == .links { return [Self(id: .title, title: "链接文字", limit: WebsiteLimits.labelLength), href] }
        guard kind == .items else { return [] }
        let limit = WebsiteLimits.itemFieldLength
        let title = Self(id: .title, title: "标题", limit: limit)
        let text = Self(id: .text, title: "正文", limit: limit, multiline: true)
        switch display ?? .cards {
        case .cards: return [title, text, image, href]
        case .list: return [title, text, image]
        case .metrics: return [Self(id: .meta, title: "数字", limit: limit), Self(id: .title, title: "说明", limit: limit)]
        case .steps: return [Self(id: .meta, title: "时间", limit: limit), title, text]
        case .faq: return [Self(id: .title, title: "问题", limit: limit), Self(id: .text, title: "回答", limit: limit, multiline: true)]
        case .logos, .gallery: return [image, itemAlt]
        }
    }

    static let itemAlt = Self(id: .alt, title: "替代文字", limit: WebsiteLimits.itemFieldLength)
    private static let href = Self(id: .href, title: "链接", limit: WebsiteLimits.hrefLength)
    private static let image = Self(id: .asset, title: "图片", limit: 0)
}

struct WebsiteContentTarget: Hashable {
    let block: String
    let element: String
    var item: String? = nil

    func read(_ key: WebsiteContentField.Key, from element: BlockElement) -> String? {
        if let item {
            guard let value = element.items.first(where: { $0.id == item }) else { return nil }
            switch key {
            case .title: return value.title
            case .text: return value.text
            case .meta: return value.meta
            case .href: return value.href
            case .asset: return value.asset ?? ""
            case .alt: return value.alt
            }
        }
        switch key {
        case .text: return element.text
        case .href: return element.href
        case .asset: return element.asset ?? ""
        case .alt: return element.alt
        case .title, .meta: return nil
        }
    }

    func write(_ value: String, key: WebsiteContentField.Key, into element: inout BlockElement) {
        if let item {
            guard let i = element.items.firstIndex(where: { $0.id == item }) else { return }
            switch key {
            case .title: element.items[i].title = value
            case .text: element.items[i].text = value
            case .meta: element.items[i].meta = value
            case .href: element.items[i].href = value
            case .asset: element.items[i].asset = value.isEmpty ? nil : value
            case .alt: element.items[i].alt = value
            }
        } else {
            switch key {
            case .text: element.text = value
            case .href: element.href = value
            case .asset: element.asset = value.isEmpty ? nil : value
            case .alt: element.alt = value
            case .title, .meta: break
            }
        }
    }
}

/// 输入缓冲不改模型；停顿后把同一元素的有效字段合成一次命令。
@MainActor final class WebsiteContentEdits: ObservableObject {
    private struct Patch {
        let target: WebsiteContentTarget
        let field: WebsiteContentField
        let original: String
        var value: String
    }
    @Published private var patches: [Patch] = []
    private var project: WebsiteProject?
    private var task: Task<Void, Never>?
    private let delay: Duration

    init(delay: Duration = .milliseconds(400)) { self.delay = delay }

    func value(_ field: WebsiteContentField, at target: WebsiteContentTarget, model: WebsiteCanvasModel) -> String {
        let committed = element(target, model: model).flatMap { target.read(field.id, from: $0) } ?? ""
        return project == model.project ? patches.first {
            $0.target == target && $0.field.id == field.id && $0.original == committed
        }?.value ?? committed : committed
    }

    func input(_ value: String, field: WebsiteContentField, at target: WebsiteContentTarget, model: WebsiteCanvasModel) {
        guard model.canEdit, let current = element(target, model: model),
              let original = target.read(field.id, from: current) else { return }
        if project != model.project { reset(); project = model.project }
        patches.removeAll { $0.target == target && $0.field.id == field.id }
        if original != value { patches.append(Patch(target: target, field: field, original: original, value: value)) }
        task?.cancel()
        let delay = delay
        task = Task { [weak self, weak model] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let model else { return }
            self?.flush(model)
        }
    }

    func flush(_ model: WebsiteCanvasModel) {
        task?.cancel(); task = nil
        guard project == model.project else { reset(); return }
        guard model.canEdit else { return }
        let edits = patches
        var remaining: [Patch] = []
        var handled: Set<WebsiteContentTarget> = []
        for patch in edits {
            let target = WebsiteContentTarget(block: patch.target.block, element: patch.target.element)
            guard handled.insert(target).inserted, var next = element(target, model: model) else { continue }
            let baseline = next
            let group = edits.filter { $0.target.block == target.block && $0.target.element == target.element }
                .filter { $0.target.read($0.field.id, from: baseline) == $0.original }
            let (invalid, valid) = group.reduce(into: ([Patch](), [Patch]())) { result, patch in
                if patch.field.problem(patch.value) != nil { result.0.append(patch) } else { result.1.append(patch) }
            }
            remaining += invalid
            for patch in valid { patch.target.write(patch.value, key: patch.field.id, into: &next) }
            if next != baseline, !apply(next, at: target, model: model) { remaining += valid }
        }
        patches = remaining
    }

    func setImage(_ reference: String?, at target: WebsiteContentTarget, model: WebsiteCanvasModel) {
        guard reference.map({ model.image(for: $0) != nil }) ?? true else { return }
        flush(model)
        guard var next = element(target, model: model), target.read(.asset, from: next) != nil else { return }
        target.write(reference ?? "", key: .asset, into: &next)
        _ = apply(next, at: target, model: model)
    }

    func hasInput(_ target: WebsiteContentTarget, field: WebsiteContentField.Key) -> Bool {
        patches.contains { $0.target == target && $0.field.id == field }
    }

    func conflicts(with draft: WebsiteDraft) -> Bool {
        patches.contains { patch in
            let element = draft.blocks.first { $0.id == patch.target.block }?.elements.first { $0.id == patch.target.element }
            return element.flatMap { patch.target.read(patch.field.id, from: $0) } != patch.original
        }
    }

    var pendingIssue: WebsiteIssue? {
        guard let patch = patches.first else { return nil }
        return WebsiteIssue(block: patch.target.block, element: patch.target.element, item: patch.target.item,
                            field: nil, severity: .error, message: patch.field.problem(patch.value) ?? "字段尚未保存")
    }

    func reset() {
        task?.cancel(); task = nil
        patches = []; project = nil
    }

    private func element(_ target: WebsiteContentTarget, model: WebsiteCanvasModel) -> BlockElement? {
        model.block(target.block)?.elements.first { $0.id == target.element }
    }

    private func apply(_ element: BlockElement, at target: WebsiteContentTarget, model: WebsiteCanvasModel) -> Bool {
        let selection = model.selection
        guard model.apply(.updateElement(block: target.block, element)) else { return false }
        // 更新文案不抢走画板或问题列表刚设定的定位。
        if model.selection != selection { model.selection = selection }
        return true
    }
}
