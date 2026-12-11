import LabsWebsiteCore
import SwiftUI

struct WebsiteGenerateSheet: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Environment(\.dismiss) private var dismiss
    @State private var submitted = false
    @State private var showIssues = false
    @State private var locatedIssue = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader("确认网站生成计划", subtitle: "双宽渲染并检查；结果将保存为新版本。")
            LabsPanel(tinted: true, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    WebsiteStyleSummary(style: model.style)
                    Divider()
                    Text("\(model.draft.blocks.count) 个区块 · 桌面 \(WebsiteWidths.desktop) px · 移动 \(WebsiteWidths.mobile) px")
                        .font(Labs.body).foregroundStyle(Labs.ink)
                    let warnings = model.issues.filter { $0.severity == .warning }.count
                    LabsBadge(text: warnings == 0 ? "无内容提醒" : "\(warnings) 项内容提醒", tone: warnings == 0 ? .neutral : .warning)
                }
            }
            if !model.blockingIssues.isEmpty {
                LabsHint(text: "有 \(model.blockingIssues.count) 项内容问题需要修正。")
            }
            switch model.renderState {
            case .running(let progress):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在\(progress.title)…").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                }
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.circle").font(Labs.body).foregroundStyle(Labs.error)
                    .fixedSize(horizontal: false, vertical: true)
            default: EmptyView()
            }
            HStack {
                if !model.issues.isEmpty || failed {
                    LabsButton(title: "查看问题", symbol: "list.bullet") { showIssues = true }
                }
                Spacer()
                LabsButton(title: "返回") { dismiss() }
                LabsButton(title: "生成并检查", kind: .primary) {
                    submitted = true
                    Task {
                        await model.generate()
                        submitted = false
                        if case .finished = model.renderState { dismiss() }
                    }
                }.disabled(!model.canEdit || submitted || !model.blockingIssues.isEmpty || model.draft.blocks.isEmpty)
            }.disabled(model.renderState.isRunning || submitted)
        }
        .padding(Labs.pagePadding).frame(width: 520).background(Labs.paper)
        .interactiveDismissDisabled(model.renderState.isRunning || submitted)
        .sheet(isPresented: $showIssues, onDismiss: {
            if locatedIssue { dismiss() }
        }) {
            WebsiteIssuesSheet(model: model) { locatedIssue = true }
        }
    }

    private var failed: Bool {
        if case .failed = model.renderState { return true }
        return false
    }
}

struct WebsiteDesignStage: View {
    enum State: Equatable { case noVersion, stale, current }
    @ObservedObject var model: WebsiteCanvasModel
    @State private var showGenerate = false
    @State private var showPreview = false

    static func state(current: WebsiteVersionRecord?, versions: [WebsiteVersionRecord]) -> State {
        if current != nil { return .current }
        return versions.isEmpty ? .noVersion : .stale
    }

    var body: some View {
        let project = model.project
        let version = model.currentVersion
        let files = project.flatMap { project in version.map { WebsiteVersionFiles(project: project, version: $0) } }
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LabsSegmented(items: WebsiteWidths.all, label: { "\($0) px" }, selection: $model.viewport)
                if version != nil {
                    Slider(value: $model.zoom, in: 0.15...1.5).frame(width: 96).accessibilityLabel("截图缩放")
                    Text("\(Int(model.zoom * 100))%").font(Labs.micro).monospacedDigit().foregroundStyle(Labs.muted)
                }
                Spacer(minLength: 0)
                if files?.folder != nil {
                    LabsButton(title: "互动预览", symbol: "globe") { showPreview = true }
                }
                if version != nil {
                    LabsButton(title: "重新生成", symbol: "arrow.clockwise") { showGenerate = true }
                        .disabled(!model.canEdit)
                }
            }.padding(8).background(Labs.paper)
            Divider()
            switch Self.state(current: version, versions: model.versions) {
            case .current:
                ScrollView([.horizontal, .vertical]) {
                    WebsiteArtifactImage(url: files?.screenshotURL(model.viewport), maxPixels: 0, label: "\(model.viewport) 像素的网站截图")
                        .frame(width: max(1, Double(model.viewport) * model.zoom))
                        .background(Labs.paper).padding(Labs.pagePadding)
                }
            case .stale, .noVersion:
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.on.rectangle").font(Labs.pageTitle).foregroundStyle(Labs.muted)
                    Text("草稿已修改，需重新生成").font(Labs.title).foregroundStyle(Labs.ink)
                    if model.versions.isEmpty { Text("还没有设计版本。生成后可预览双宽截图。").font(Labs.caption).foregroundStyle(Labs.muted) }
                    LabsButton(title: "生成", symbol: "play", kind: .primary) { showGenerate = true }.disabled(!model.canEdit)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Labs.wash)
        .sheet(isPresented: $showGenerate) { WebsiteGenerateSheet(model: model) }
        .sheet(isPresented: $showPreview) {
            if let folder = files?.folder { WebsiteInteractivePreview(folder: folder, width: model.viewport) }
        }
        .onChange(of: model.project) { _, _ in showPreview = false }
        .onChange(of: version?.id) { _, _ in showPreview = false }
    }
}
