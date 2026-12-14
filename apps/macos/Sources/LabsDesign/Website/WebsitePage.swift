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
                              model.stage == .design ? AnyView(WebsiteChatSidebar(model: model, chat: model.designChat))
                                                     : AnyView(WebsiteContentInspector(model: model))
                          },
                          designBoard: { AnyView(WebsiteDesignStage(model: $0)) },
                          stageAction: { AnyView(WebsiteStageAction(model: $0)) })
    }
}

/// 发布在设计阶段内完成，关闭后保留画布状态。
@MainActor
private struct WebsiteStageAction: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var publishing = false

    var body: some View {
        switch model.stage {
        case .content:
            LabsButton(title: "预览设计", symbol: "rectangle", kind: .primary) { model.stage = .design }
                .disabled(model.draft.blocks.isEmpty || model.renderState.isRunning)
        case .design:
            LabsButton(title: "发布", kind: .primary) { publishing = true }
                .disabled(model.project == nil || model.renderState.isRunning)
                .sheet(isPresented: $publishing) {
                    WebsiteDeliveryView(model: model)
                }
                .onChange(of: model.project) { _, _ in publishing = false }
        case .wireframe: EmptyView()
        }
    }
}
