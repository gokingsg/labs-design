import AppKit
import LabsWebsiteCore
import SwiftUI
import UniformTypeIdentifiers

/// 插入缝隙与编辑命令的「移动后索引」不是同一个坐标。
enum WebsiteCanvasEdits {
    static func movedIndex(from: Int, gap: Int, count: Int) -> Int? {
        guard (0..<count).contains(from), (0...count).contains(gap) else { return nil }
        return gap > from ? gap - 1 : gap
    }

    @MainActor static func removeSelection(_ model: WebsiteCanvasModel) {
        guard let block = model.selectedBlock else { return }
        if let element = model.selectedElement {
            model.apply(.removeElement(block: block.id, element: element.id))
        } else if model.apply(.removeBlock(block.id)), model.selectedBlock == nil {
            model.select(block: nil)
        }
    }
}

enum WebsiteCanvasKey: Equatable {
    case delete, duplicate, undo, redo, previous, next

    /// 数字为 AppKit 虚拟键码；组合键按字符识别，适配键盘布局。
    init?(code: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags, editingText: Bool) {
        guard !editingText else { return nil }
        let flags = modifiers.intersection([.command, .shift, .option, .control])
        switch (flags, characters?.lowercased(), code) {
        case ([], _, 51), ([], _, 117): self = .delete
        case (.command, "d", _): self = .duplicate
        case (.command, "z", _): self = .undo
        case ([.command, .shift], "z", _): self = .redo
        case ([], _, 126): self = .previous
        case ([], _, 125): self = .next
        default: return nil
        }
    }

    @MainActor @discardableResult func perform(on model: WebsiteCanvasModel) -> Bool {
        guard model.stage == .wireframe || model.stage == .content else { return false }
        switch self {
        case .previous, .next:
            let blocks = model.draft.blocks
            guard !blocks.isEmpty else { return false }
            let current = blocks.firstIndex { $0.id == model.selection.block }
            let index = current.map { min(max($0 + (self == .next ? 1 : -1), 0), blocks.count - 1) }
                ?? (self == .next ? 0 : blocks.count - 1)
            model.select(block: blocks[index].id)
        case .undo:
            guard model.canEdit, model.canUndo else { return false }
            model.undo()
        case .redo:
            guard model.canEdit, model.canRedo else { return false }
            model.redo()
        case .delete:
            guard model.stage == .wireframe, model.canEdit, model.selectedBlock != nil else { return false }
            WebsiteCanvasEdits.removeSelection(model)
        case .duplicate:
            guard model.stage == .wireframe, model.canEdit, let block = model.selectedBlock else { return false }
            model.apply(.duplicateBlock(block.id))
        }
        return true
    }
}

/// 监听只覆盖此页所在的窗口，任何文本输入（含后续内容检查器）交还 AppKit。
struct WebsiteCanvasKeyMonitor: NSViewRepresentable {
    var model: WebsiteCanvasModel

    final class Listener: NSView {
        weak var model: WebsiteCanvasModel?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, !self.isHiddenOrHasHiddenAncestor, let window = self.window, event.window === window,
                      let model = self.model,
                      let key = WebsiteCanvasKey(code: event.keyCode, characters: event.charactersIgnoringModifiers,
                                                 modifiers: event.modifierFlags,
                                                 editingText: window.firstResponder is NSTextInputClient),
                      key.perform(on: model) else { return event }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        }
    }

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { view.model = model }
    static func dismantleNSView(_ view: Listener, coordinator: ()) { view.stop() }
}

enum WebsiteCanvasDrop {
    enum Target {
        case gap(Int)
        case blockEdge(String, after: Bool)
        case end
        case block(String)
        case image(block: String, element: String)
        case item(block: String, element: String, item: String)
        /// 眉题、标题、正文、按钮：只接收来源文案。
        case text(block: String, element: String)
    }

    /// 落点与高度须在同一个局部坐标系内；中线归下半区。
    static func insertionIndex(blockIndex: Int, dropY: CGFloat, blockHeight: CGFloat) -> Int {
        blockIndex + (dropY >= blockHeight / 2 ? 1 : 0)
    }

    static func insertionIndex(for target: Target, in blocks: [WebsiteBlock]) -> Int? {
        switch target {
        case .gap(let index): (0...blocks.count).contains(index) ? index : nil
        case .blockEdge(let id, let after): blocks.firstIndex { $0.id == id }.map { $0 + (after ? 1 : 0) }
        case .end: blocks.count
        default: nil
        }
    }

    @MainActor @discardableResult static func apply(_ text: String, to target: Target, model: WebsiteCanvasModel) -> Bool {
        guard model.canEdit, let payload = WebsiteDragPayload(text) else { return false }
        switch (payload, target) {
        case let (.preset(id), target):
            guard model.stage == .wireframe, let index = insertionIndex(for: target, in: model.draft.blocks) else { return false }
            return model.apply(.insertBlock(preset: id, at: index))
        case let (.asset(reference), target):
            guard (model.stage == .wireframe || model.stage == .content), model.image(for: reference) != nil else { return false }
            if case .text = target { return false }
            return assign(reference, to: target, model: model)
        case let (.source(sourceID, kind, item), target):
            guard model.stage == .wireframe || model.stage == .content else { return false }
            switch kind {
            case .text:
                guard let text = model.sourceText(source: sourceID, item: item) else { return false }
                return assignText(text, to: target, model: model)
            case .image, .icon:
                switch target {
                case .gap, .blockEdge, .end, .text: return false
                default: break
                }
                guard let reference = model.importSourceImage(source: sourceID, item: item) else { return false }
                return assign(reference, to: target, model: model)
            case .color:
                return false
            }
        }
    }

    /// 来源文案落到文字元素或条目上：替换文字；按钮 / 链接条目带上来源里的链接（若有）。
    @MainActor private static func assignText(_ text: SourceText, to target: Target, model: WebsiteCanvasModel) -> Bool {
        switch target {
        case let .text(block, id):
            guard var element = model.block(block)?.elements.first(where: { $0.id == id }) else { return false }
            element.text = text.text
            if element.kind == .button, !text.href.isEmpty { element.href = text.href }
            return model.apply(.updateElement(block: block, element))
        case let .item(block, element, id):
            guard let group = model.block(block)?.elements.first(where: { $0.id == element }),
                  var item = group.items.first(where: { $0.id == id }) else { return false }
            item.title = text.text
            if group.kind == .links || text.role == .link || text.role == .navigation || text.role == .button,
               !text.href.isEmpty { item.href = text.href }
            return model.apply(.updateItem(block: block, element: element, item))
        default: return false
        }
    }

    @MainActor private static func assign(_ reference: String, to target: Target, model: WebsiteCanvasModel) -> Bool {
        switch target {
        case .gap, .blockEdge, .end, .text: return false
        case .block(let id):
            guard let block = model.block(id), !block.elements.contains(where: { $0.kind == .image }),
                  model.apply(.addElement(block: id, kind: .image, at: nil)),
                  let element = model.selectedElement, model.selection.block == id else { return false }
            return assign(reference, to: .image(block: id, element: element.id), model: model)
        case let .image(block, id):
            guard var element = model.block(block)?.elements.first(where: { $0.id == id && $0.kind == .image }) else { return false }
            element.asset = reference
            return model.apply(.updateElement(block: block, element))
        case let .item(block, element, id):
            guard let group = model.block(block)?.elements.first(where: { $0.id == element && $0.kind == .items }),
                  var item = group.items.first(where: { $0.id == id }) else { return false }
            item.asset = reference
            return model.apply(.updateItem(block: block, element: element, item))
        }
    }

    @MainActor @discardableResult static func moveBlock(_ id: String, toGap gap: Int, model: WebsiteCanvasModel) -> Bool {
        moveBlock(id, to: .gap(gap), model: model)
    }

    @MainActor @discardableResult static func moveBlock(_ id: String, to target: Target, model: WebsiteCanvasModel) -> Bool {
        let blocks = model.draft.blocks
        guard model.canEdit, model.stage == .wireframe,
              let gap = insertionIndex(for: target, in: blocks), let from = blocks.firstIndex(where: { $0.id == id }),
              let to = WebsiteCanvasEdits.movedIndex(from: from, gap: gap, count: blocks.count), from != to else { return false }
        return model.apply(.moveBlock(id, to: to))
    }

    @MainActor @discardableResult static func moveElement(_ id: String, block: String, toGap gap: Int,
                                                         model: WebsiteCanvasModel) -> Bool {
        guard model.canEdit, model.stage == .wireframe, model.selection.block == block,
              let elements = model.block(block)?.elements, let from = elements.firstIndex(where: { $0.id == id }),
              let to = WebsiteCanvasEdits.movedIndex(from: from, gap: gap, count: elements.count) else { return false }
        return model.apply(.moveElement(block: block, element: id, to: to))
    }
}

/// 排序载荷只在本进程可见，与 WC06 的公开文本载荷隔离。
enum WebsiteCanvasDrag {
    static let block = UTType(exportedAs: "labs.design.website.block-order")
    static let element = UTType(exportedAs: "labs.design.website.element-order")

    static func provider(_ id: String, type: UTType) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { done in
            done(Data(id.utf8), nil)
            return nil
        }
        return provider
    }

    @MainActor static func receive(_ providers: [NSItemProvider], type: UTType, model: WebsiteCanvasModel,
                                   action: @escaping @MainActor (String) -> Void) -> Bool {
        guard let project = model.project,
              let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) }) else { return false }
        let finish: @Sendable (String?) -> Void = { [weak model] value in
            guard let value else { return }
            Task { @MainActor in
                guard model?.project == project else { return }
                action(value)
            }
        }
        if type == .plainText {
            guard provider.canLoadObject(ofClass: NSString.self) else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                finish((object as? NSString).map { $0 as String })
            }
        } else {
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                finish(data.flatMap { String(data: $0, encoding: .utf8) })
            }
        }
        return true
    }
}
