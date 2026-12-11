import SwiftUI
import UniformTypeIdentifiers

/// 空白开始页仍引用原有修饰器签名；空稿的结构落点由工作区手势处理。
enum WebsiteBoardDropRegion {
    case end
    struct Hover {}
}

@MainActor
struct WebsiteBoardDrop: ViewModifier {
    @ObservedObject var model: WebsiteCanvasModel
    var blockID: String? = nil
    var acceptsBlockMedia = false
    @Binding var mediaTargeted: Bool

    init(model: WebsiteCanvasModel, blockID: String? = nil, acceptsBlockMedia: Bool = false,
         mediaTargeted: Binding<Bool> = .constant(false)) {
        self.model = model
        self.blockID = blockID
        self.acceptsBlockMedia = acceptsBlockMedia
        _mediaTargeted = mediaTargeted
    }

    init(model: WebsiteCanvasModel, region _: WebsiteBoardDropRegion, hover _: Binding<WebsiteBoardDropRegion.Hover?>) {
        self.init(model: model)
    }

    func body(content: Content) -> some View {
        if let blockID, acceptsBlockMedia, model.canEdit, model.stage == .wireframe || model.stage == .content {
            content.onDrop(of: [.plainText], isTargeted: $mediaTargeted) { providers in
                mediaTargeted = false
                return WebsiteCanvasDrag.receive(providers, type: .plainText, model: model) { value in
                    WebsiteCanvasDrop.apply(value, to: .block(blockID), model: model)
                }
            }
        } else { content }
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
