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
private struct WebsitePageHost: View {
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
        return WebsiteCanvasModel(store: store,
                                  pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                  exporter: WebsiteExporter(store: store))
    }

    var body: some View {
        WebsiteCanvasPage(model: model, library: library, projectID: projectID,
                          drawer: { AnyView(WebsiteDrawer(model: $0)) })
            .onDisappear { model.flushSave() }
    }
}
