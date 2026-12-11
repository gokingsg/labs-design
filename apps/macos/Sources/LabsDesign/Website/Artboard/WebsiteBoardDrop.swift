import SwiftUI
import UniformTypeIdentifiers

/// 按命中区域分别记录悬停；相邻区域收到迟到的退出事件时，不清掉新的插入提示。
enum WebsiteBoardDropRegion: Equatable {
    case gap(Int), block(String), end

    struct Hover: Equatable {
        let region: WebsiteBoardDropRegion
        let index: Int
    }

    func target(y: CGFloat, height: CGFloat) -> WebsiteCanvasDrop.Target {
        switch self {
        case .gap(let index): .gap(index)
        case .block(let id):
            .blockEdge(id, after: WebsiteCanvasDrop.insertionIndex(blockIndex: 0, dropY: y, blockHeight: height) == 1)
        case .end: .end
        }
    }
}

struct WebsiteBoardDrop: ViewModifier {
    @ObservedObject var model: WebsiteCanvasModel
    let region: WebsiteBoardDropRegion
    @Binding var hover: WebsiteBoardDropRegion.Hover?
    var acceptsBlockMedia = false
    var mediaTargeted: Binding<Bool> = .constant(false)
    @State private var height: CGFloat = 0

    private var types: [UTType] {
        guard model.canEdit else { return [] }
        var types: [UTType] = model.stage == .wireframe ? [WebsiteDrawerDrag.preset, WebsiteCanvasDrag.block] : []
        if acceptsBlockMedia && (model.stage == .wireframe || model.stage == .content) { types.append(.plainText) }
        return types
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onDrop(of: types, delegate: Receiver(model: model, region: region, height: height, types: types,
                                                  hover: $hover, mediaTargeted: mediaTargeted))
    }

    private struct Receiver: DropDelegate {
        let model: WebsiteCanvasModel
        let region: WebsiteBoardDropRegion
        let height: CGFloat
        let types: [UTType]
        @Binding var hover: WebsiteBoardDropRegion.Hover?
        @Binding var mediaTargeted: Bool

        private func type(in info: DropInfo) -> UTType? {
            types.first { info.hasItemsConforming(to: [$0]) }
        }

        func validateDrop(info: DropInfo) -> Bool { type(in: info) != nil }
        func dropEntered(info: DropInfo) { _ = dropUpdated(info: info) }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard let type = type(in: info) else { return DropProposal(operation: .forbidden) }
            let target = region.target(y: info.location.y, height: height)
            if type == .plainText {
                mediaTargeted = true
            } else if let index = WebsiteCanvasDrop.insertionIndex(for: target, in: model.draft.blocks) {
                let next = WebsiteBoardDropRegion.Hover(region: region, index: index)
                if hover != next { hover = next }
            }
            return DropProposal(operation: type == WebsiteCanvasDrag.block ? .move : .copy)
        }

        func dropExited(info: DropInfo) { clear() }

        func performDrop(info: DropInfo) -> Bool {
            clear()
            guard let type = type(in: info) else { return false }
            let target = region.target(y: info.location.y, height: height)
            let model = model
            return WebsiteCanvasDrag.receive(info.itemProviders(for: [type]), type: type, model: model) { value in
                if type == WebsiteCanvasDrag.block { WebsiteCanvasDrop.moveBlock(value, to: target, model: model) }
                else if type == .plainText, case .blockEdge(let id, _) = target {
                    WebsiteCanvasDrop.apply(value, to: .block(id), model: model)
                } else { WebsiteCanvasDrop.apply(value, to: target, model: model) }
            }
        }

        private func clear() {
            if hover?.region == region { hover = nil }
            if mediaTargeted { mediaTargeted = false }
        }
    }
}

/// 提示只覆盖间隙，不改变命中框或推开区块，避免拖过中线时落点跳动。
struct WebsiteBoardInsertionIndicator: View {
    let zoom: Double

    var body: some View {
        ZStack {
            Rectangle().fill(Labs.accentSoft)
            Capsule().fill(Labs.link).frame(height: 2 * Labs.hairlineWidth / zoom)
            Text("松开插入到这里").font(Labs.caption).foregroundStyle(Labs.link)
                .padding(.horizontal, Labs.radiusM).padding(.vertical, Labs.radiusXS)
                .background(Labs.paper, in: Capsule()).scaleEffect(1 / zoom)
        }
        .frame(height: Labs.controlHeight / zoom)
        .allowsHitTesting(false)
    }
}
