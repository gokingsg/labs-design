import AppKit
import LabsGraphCanvas
import LabsGraphCore
import SwiftUI

@MainActor
enum CanvasBodyFactory {
    static func make(for node: GraphNode, model: CanvasPageModel, snapshot: Bool = false) -> NSView? {
        guard let def = NodeCatalog.standard.definition(node.data.defId), mounts(def) else { return nil }
        var body = CanvasNodeBody(model: model, id: node.id, definition: def)
        body.reportsHeight = !snapshot
        return CanvasScaledHostingView(body)
    }

    static func mounts(_ def: NodeDefinition) -> Bool {
        (def.executor != .unavailable && kinds.contains(def.id)) || def.param != nil
    }

    static let kinds: Set<String> = ["io.brief", "io.image", "io.output", "M1", "M2", "M2.finish", "io.m1lab", "io.m2lab",
                                     "prompt.creative", "design.rationale", "image.fusion", "image.separate", "image.vectorize",
                                     "design.palette", "io.style", "io.character", "design.slideStyle", "design.slideStyleAuto", "design.presentation"]
}

struct CanvasBodyDerivation {
    let definition: String
    let sourcePort: String
    let offset: CGFloat

    init?(source: GraphNode) {
        switch source.data.defId {
        // 网页 continueRefine 通用实现写 image；M1 在注册表的实际出口是 candidates。
        case "M1", "io.m1lab": (definition, sourcePort, offset) = ("M2", "candidates", 340)
        case "M2", "io.m2lab", "image.fusion": (definition, sourcePort, offset) = ("M2", "image", 340)
        case "io.character": (definition, sourcePort, offset) = ("io.image", "image", 450)
        default: return nil
        }
    }

    func command(source: GraphNode, candidate: Int?) -> GraphCommand {
        // 派生节点放在源节点右侧，源节点被拉宽时不与之重叠。
        let x = source.position.x + max(offset, (source.width ?? source.style?.width ?? 0) + Double(Labs.gridGap * 3)), y = source.position.y
        let position = definition == "M2" ? CGPoint(x: floor(x + 0.5), y: floor(y + 0.5)) : CGPoint(x: x, y: y)
        let node = CanvasPageModel.placedNode(definition, at: position)
        let edge = GraphEdge(id: GraphIDGenerator.shared.nextId("e"), source: source.id, sourceHandle: sourcePort,
                             target: node.id, targetHandle: "image", extra: definition == "M2" ? ["type": "default"] : [:])
        var commands: [GraphCommand] = []
        if let candidate {
            commands.append(.setParams(source.id, source.data.params.merging(["selectedCand": .number(Double(candidate))]) { _, next in next }))
        }
        return .batch(commands + [.addNodes([node]), .connect(edge)])
    }
}

/// 一次连续输入只提交一次；外部撤销或属性栏改值后，不允许迟到的草稿覆盖文档。
@MainActor
final class CanvasBodyEdits {
    struct Field: Hashable { let id: String; let key: String }
    private struct Pending { let base: String; let text: String; let timer: Task<Void, Never> }
    private weak var model: CanvasPageModel?
    private var pending: [Field: Pending] = [:]

    init(model: CanvasPageModel) { self.model = model }
    func current(_ field: Field) -> String {
        model?.document.nodes.first { $0.id == field.id }?.data.params[field.key]?.stringValue ?? ""
    }

    func change(_ field: Field, to text: String) {
        let base = current(field)
        cancel(field)
        guard text != base else { return }
        let timer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.flush(field) }
        }
        pending[field] = Pending(base: base, text: text, timer: timer)
    }

    func cancel(_ field: Field) { pending.removeValue(forKey: field)?.timer.cancel() }

    func flush(_ field: Field) {
        guard let edit = pending.removeValue(forKey: field) else { return }
        edit.timer.cancel()
        guard current(field) == edit.base else { return }
        model?.updateParams(field.id, patch: [field.key: .string(edit.text)])
    }

    func flush() {
        for field in pending.keys.sorted(by: { ($0.id, $0.key) < ($1.id, $1.key) }) { flush(field) }
    }
}

struct CanvasBodyText: View {
    let edits: CanvasBodyEdits
    let field: CanvasBodyEdits.Field
    let stored: String
    let label: String
    let placeholder: String
    let rows: Int
    var limit: Int? = nil
    var availableHeight: CGFloat? = nil
    var fillsBody = false
    @State private var draft: String?
    @FocusState private var focused: Bool

    var body: some View {
        let text = draft ?? stored
        ZStack(alignment: .topLeading) {
            CanvasIMETextView(text: text, focused: $focused, label: label) { value in
                let next = limit.map { String(value.prefix($0)) } ?? value
                draft = next
                edits.change(field, to: next)
            }
            if text.isEmpty {
                Text(placeholder).foregroundStyle(Labs.muted).lineLimit(rows)
                    .padding(Labs.radiusS).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .font(Labs.body)
        .frame(height: fillsBody ? (availableHeight ?? Labs.nodePromptMinimumHeight)
               : min(availableHeight ?? .infinity, Labs.editorLineHeight * CGFloat(max(rows, 3)) + 2 * Labs.radiusS))
        .clipped()
        .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).stroke(focused ? Labs.link : Labs.hairline, lineWidth: Labs.hairlineWidth))
        .onChange(of: focused) { _, active in if !active { edits.flush(field) } }
        .onChange(of: stored) { _, value in
            // 自己提交回来的值不动草稿；只有不在输入时的外部修改（撤销、运行写回）才同步进来。
            guard !focused, value != draft else { return }
            draft = nil
            edits.cancel(field)
        }
        // 离视口/切页时保留最后一笔，不在卸载时同步重入画布布局。
        .onDisappear { Task { @MainActor in edits.flush(field) } }
    }
}

/// 节点内的多行输入。SwiftUI TextEditor 在外部值回写时会重设文本，冲掉输入法正在组字的拼音；
/// 这里组字期间不上报、输入焦点在时不被外部值覆盖（用户实测 2026-12-09）。
struct CanvasIMETextView: NSViewRepresentable {
    let text: String
    @FocusState.Binding var focused: Bool
    let label: String
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.font = .systemFont(ofSize: Labs.bodySize)
        view.textColor = NSColor(Labs.ink)
        view.insertionPointColor = NSColor(Labs.ink)
        view.textContainerInset = NSSize(width: Labs.radiusS / 2, height: Labs.radiusS)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.string = text
        view.setAccessibilityLabel(label)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        // 正在输入（第一响应者或组字中）时不回写，避免打断输入法。
        let editing = view.window?.firstResponder === view || view.hasMarkedText()
        if !editing, view.string != text { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CanvasIMETextView
        init(_ parent: CanvasIMETextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            parent.onChange(view.string)
        }

        func textDidBeginEditing(_ notification: Notification) { parent.focused = true }

        func textDidEndEditing(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.onChange(view.string) }
            parent.focused = false
        }
    }
}

/// 节点体按画布坐标排版，再用 scaleEffect 缩到当前缩放；SwiftUI 的点击判定随之换算。
/// 不能交给 NSView 边界缩放：那样绘制正确但点击坐标不缩放（PC12 实测，2026-12-09）。
final class CanvasBodyScale: ObservableObject {
    @Published var size: CGSize = .zero
    @Published var scale: CGFloat = 1
}

struct CanvasScaledBodyRoot<Content: View>: View {
    @ObservedObject var layout: CanvasBodyScale
    let content: Content

    var body: some View {
        content
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
            .scaleEffect(layout.scale, anchor: .topLeading)
            .frame(width: layout.size.width * layout.scale, height: layout.size.height * layout.scale, alignment: .topLeading)
    }
}

final class CanvasScaledHostingView<Content: View>: NSHostingView<CanvasScaledBodyRoot<Content>>, CanvasScaledBody {
    private let layout: CanvasBodyScale

    init(_ content: Content) {
        let layout = CanvasBodyScale()
        self.layout = layout
        super.init(rootView: CanvasScaledBodyRoot(layout: layout, content: content))
        // PC02 控制尺寸与缩放，不向画布宿主安装 SwiftUI 理想尺寸约束。
        sizingOptions = []
    }

    @available(*, unavailable)
    required init(rootView: CanvasScaledBodyRoot<Content>) { fatalError("用 init(_:) 构造") }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func canvasLayout(size: CGSize, scale: CGFloat) {
        if layout.size != size { layout.size = size }
        if layout.scale != scale { layout.scale = scale }
    }
}

/// 画布上的节点体宿主（测试按此类型查找）。
typealias CanvasNodeBodyHost = CanvasScaledHostingView<CanvasNodeBody>
