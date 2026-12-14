import LabsWebsiteCore
import Observation
import SwiftUI

/// 测量、指针、落点都使用工作区的可见坐标（不受网站画板的缩放影响）。
@MainActor @Observable
final class WebsiteCanvasDragSession {
    nonisolated static let coordinateSpace = "website-canvas-workspace"
    static let minimumDistance: CGFloat = 4
    private static let scrollEdge: CGFloat = 40

    enum Payload: Equatable {
        case block(String), preset(String)
    }

    struct Preview: Equatable {
        let name: String
        let symbol: String
    }

    private(set) var payload: Payload?
    private(set) var preview: Preview?
    private(set) var pointer: CGPoint?
    private(set) var insertionIndex: Int?
    private(set) var scrollDirection = 0
    var viewport: CGRect = .null { didSet { updateScrollDirection() } }
    var drawer: CGRect = .null { didSet { updateScrollDirection() } }
    @ObservationIgnored var blockFrames: [String: CGRect] = [:]
    @ObservationIgnored private var project: WebsiteProject?

    static func isEnabled(for model: WebsiteCanvasModel) -> Bool {
        (model.stage == .wireframe || model.stage == .content) && model.canEdit
    }

    func update(_ payload: Payload, preview: Preview, start: CGPoint, at pointer: CGPoint, model: WebsiteCanvasModel) {
        guard Self.isEnabled(for: model) else { cancel(); return }
        if case .preset = payload, model.stage != .wireframe { cancel(); return }
        if self.payload == nil {
            guard hypot(pointer.x - start.x, pointer.y - start.y) >= Self.minimumDistance else { return }
            self.payload = payload
            self.preview = preview
            project = model.project
        }
        guard self.payload == payload, project == model.project else { return }
        self.pointer = pointer
        updateScrollDirection()
        refreshTarget(model: model)
    }

    func refreshTarget(model: WebsiteCanvasModel) {
        guard let pointer, Self.isEnabled(for: model), project == model.project else { return }
        let next = target(at: pointer, blocks: model.draft.blocks)
        if insertionIndex != next { insertionIndex = next }
    }

    private func inBoard(_ point: CGPoint) -> Bool { viewport.contains(point) && !drawer.contains(point) }

    private func target(at point: CGPoint, blocks: [WebsiteBlock]) -> Int? {
        guard inBoard(point) else { return nil }
        // 画板的空白边距和区块之间的缝隙也可落下，取相邻区块之间的插入位。
        for (index, block) in blocks.enumerated() {
            guard let frame = blockFrames[block.id], !frame.isEmpty else { return nil }
            if point.y < frame.minY { return index }
            if point.y < frame.maxY {
                return WebsiteCanvasDrop.insertionIndex(blockIndex: index, dropY: point.y - frame.minY,
                                                        blockHeight: frame.height)
            }
        }
        return blocks.count
    }

    /// 每次只滚动少量点数，大于一屏的单个区块也能经过中线。
    private func updateScrollDirection() {
        let next: Int
        if let pointer, inBoard(pointer) {
            let edge = min(Self.scrollEdge, viewport.height / 2)
            if pointer.y - viewport.minY < edge { next = -1 }
            else if viewport.maxY - pointer.y < edge { next = 1 }
            else { next = 0 }
        } else { next = 0 }
        if scrollDirection != next { scrollDirection = next }
    }

    @discardableResult
    func finish(_ payload: Payload, at point: CGPoint, model: WebsiteCanvasModel) -> Bool {
        guard self.payload == payload else { return false }
        defer { cancel() }
        guard Self.isEnabled(for: model), project == model.project,
              let index = target(at: point, blocks: model.draft.blocks) else { return false }
        switch payload {
        case .block(let id): return WebsiteCanvasDrop.moveBlock(id, toGap: index, model: model)
        case .preset(let id): return model.apply(.insertBlock(preset: id, at: index))
        }
    }

    func cancel(_ source: Payload? = nil) {
        guard source == nil || source == payload else { return }
        payload = nil; preview = nil; pointer = nil; insertionIndex = nil; project = nil
        updateScrollDirection()
    }
}

@MainActor
struct WebsiteCanvasDragSource: ViewModifier {
    let model: WebsiteCanvasModel
    let payload: WebsiteCanvasDragSession.Payload
    let preview: WebsiteCanvasDragSession.Preview
    var takesPriority = false
    @GestureState private var tracking = false

    func body(content: Content) -> some View {
        if WebsiteCanvasDragSession.isEnabled(for: model) {
            // 沿用 Labs 禁用态的 0.4 透明度，不改变来源的布局和命中框。
            source(content.opacity(model.canvasDrag.payload == payload ? 0.4 : 1))
                .onChange(of: tracking) { _, active in
                    // 正常松手已由 onEnded 提交；取消手势不会收到 onEnded。
                    if !active { model.canvasDrag.cancel(payload) }
                }
                .onDisappear { model.canvasDrag.cancel(payload) }
        } else { content }
    }

    @ViewBuilder private func source<Source: View>(_ content: Source) -> some View {
        if takesPriority { content.highPriorityGesture(drag) }
        else { content.simultaneousGesture(drag) }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: WebsiteCanvasDragSession.minimumDistance,
                    coordinateSpace: .named(WebsiteCanvasDragSession.coordinateSpace))
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { value in
                model.canvasDrag.update(payload, preview: preview, start: value.startLocation, at: value.location, model: model)
            }
            .onEnded { value in model.canvasDrag.finish(payload, at: value.location, model: model) }
    }
}

@MainActor
struct WebsiteCanvasDragLabel: View {
    let session: WebsiteCanvasDragSession

    var body: some View {
        GeometryReader { workspace in
            if let preview = session.preview, let pointer = session.pointer {
                let width = Labs.controlHeight * 4
                let halfWidth = width / 2
                let lead = halfWidth + Labs.radiusM
                let center = pointer.x + lead + halfWidth <= workspace.size.width ? pointer.x + lead : pointer.x - lead
                Label(preview.name, systemImage: preview.symbol)
                    .font(Labs.caption).lineLimit(1).foregroundStyle(Labs.link)
                    .padding(.horizontal, Labs.radiusM)
                    .frame(width: width, height: Labs.controlHeight)
                    .background(Labs.paper, in: Capsule())
                    .overlay { Capsule().strokeBorder(Labs.link, lineWidth: Labs.hairlineWidth) }
                    .position(x: max(halfWidth, min(workspace.size.width - halfWidth, center)),
                              y: max(Labs.controlHeight / 2, min(workspace.size.height - Labs.controlHeight / 2,
                                                                 pointer.y - Labs.radiusL)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
