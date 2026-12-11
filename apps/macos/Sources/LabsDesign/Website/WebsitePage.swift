import LabsWebsiteCore
import SwiftUI

// WC10 · 网站画布正式入口（集成负责人维护）：持有一份界面模型，注入正式的存储、生成流水线与导出，
// 并把 WC06 抽屉、WC07 检查器 / 设计 / 交付接进 WC05 的页面。

@MainActor
struct WebsitePage: View {
    @EnvironmentObject private var library: ProjectLibrary
    let projectID: String?

    var body: some View {
        WebsitePageHost(library: library, projectID: projectID)
    }
}

@MainActor
struct WebsitePageHost: View {
    @StateObject private var model: WebsiteCanvasModel
    let library: ProjectLibrary
    let projectID: String?

    init(library: ProjectLibrary, projectID: String?) {
        self.library = library
        self.projectID = projectID
        _model = StateObject(wrappedValue: WebsitePageHost.makeModel())
    }

    static func makeModel() -> WebsiteCanvasModel {
        let store = FileWebsiteStore()
        let sources = FileWebsiteSourceStore()
        return WebsiteCanvasModel(store: store,
                                  pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                  exporter: WebsiteExporter(store: store),
                                  sources: sources,
                                  capturer: { WKWebsiteSourceCapturer(store: sources) },
                                  inferrer: WebsiteWireframeInferrer(),
                                  agentPlanner: WebsiteAgentPlanner(),
                                  agentRunner: PiAgentRunner())
    }

    var body: some View {
        WebsitePageHost.page(model: model, library: library, projectID: projectID)
            .onDisappear { model.flushSave() }
    }

    /// 正式接线（应用与 WC10 联调测试共用同一份）。
    static func page(model: WebsiteCanvasModel, library: ProjectLibrary, projectID: String?) -> WebsiteCanvasPage {
        WebsiteCanvasPage(model: model, library: library, projectID: projectID,
                          drawer: { AnyView(WebsiteDrawer(model: $0)) },
                          inspector: { model in
                              model.stage == .design ? AnyView(WebsiteDesignInspector(model: model))
                                                     : AnyView(WebsiteContentInspector(model: model))
                          },
                          designBoard: { AnyView(WebsiteDesignStage(model: $0)) },
                          deliveryPage: { AnyView(WebsiteDeliveryView(model: $0)) },
                          stageAction: { AnyView(WebsiteStageAction(model: $0)) })
    }
}

/// 页头主按钮：内容阶段「生成」（弹生成确认，成功后进入设计）；设计阶段「去交付」。
@MainActor
private struct WebsiteStageAction: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var confirming = false

    var body: some View {
        Group {
            switch model.stage {
            case .content:
                LabsButton(title: "生成", symbol: "sparkles", kind: .primary) { confirming = true }
                    .disabled(!model.canEdit || model.draft.blocks.isEmpty || model.renderState.isRunning)
            case .design:
                // 重新生成在设计画板自带的工具条里，这里只放下一步。
                LabsButton(title: "去交付", symbol: "arrow.right", kind: .primary) { model.stage = .delivery }
                    .disabled(model.versions.isEmpty || model.renderState.isRunning)
            default: EmptyView()
            }
        }
        .sheet(isPresented: $confirming, onDismiss: {
            if case .finished = model.renderState, model.stage == .content { model.stage = .design }
        }) { WebsiteGenerateSheet(model: model) }
    }
}
