import LabsWebsiteCore
import SwiftUI

struct WebsiteGenerateSheet: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Environment(\.dismiss) private var dismiss
    @State private var saveTask: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader("保存设计版本", subtitle: "双宽渲染并检查；结果将保存为新版本。")
            LabsPanel(tinted: true, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    WebsiteStyleSummary(style: model.style)
                    Divider()
                    Text("\(model.draft.blocks.count) 个区块 · 桌面 \(WebsiteWidths.desktop) px · 移动 \(WebsiteWidths.mobile) px")
                        .font(Labs.body).foregroundStyle(Labs.ink)
                }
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
                Spacer()
                if let saveTask {
                    LabsButton(title: "取消保存") { saveTask.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    LabsButton(title: "返回") { dismiss() }
                    LabsButton(title: "保存设计稿", kind: .primary) {
                        saveTask = Task {
                            await model.generate(designDraft: true)
                            saveTask = nil
                            if case .finished = model.renderState { dismiss() }
                        }
                    }.disabled(!model.canEdit || model.draft.blocks.isEmpty)
                }
            }
        }
        .padding(Labs.pagePadding).frame(width: 520).background(Labs.paper)
        .interactiveDismissDisabled(saveTask != nil)
        .onDisappear { saveTask?.cancel() }
    }
}

struct WebsiteDesignStage: View {
    enum State: Equatable { case noVersion, stale, current }
    @ObservedObject var model: WebsiteCanvasModel
    @State private var retry = 0
    @State private var showGenerate = false
    // 只有拿到完整输入才呈现弹窗，避免首次点击时 sheet 捕获到空草稿。
    private struct Comparison: Identifiable {
        let id = UUID()
        let project: WebsiteProject
        let draft: WebsiteDraft
        let width: Int
    }
    private struct Preview: Identifiable {
        let id = UUID()
        let folder: URL
        let width: Int
    }
    @State private var comparison: Comparison?
    @State private var preview: Preview?
    @State private var width = WebsiteWidths.desktop

    static func state(current: WebsiteVersionRecord?, versions: [WebsiteVersionRecord]) -> State {
        if current != nil { return .current }
        return versions.isEmpty ? .noVersion : .stale
    }

    var body: some View {
        let project = model.project
        let version = model.currentVersion
        let files = project.flatMap { project in version.map { WebsiteVersionFiles(project: project, version: $0) } }
        VStack(spacing: 0) {
            HStack(spacing: Labs.radiusS) {
                LabsSegmented(items: [1440, 768, 375], label: { "\($0)" }, selection: $width)
                Spacer(minLength: 0)
                if model.fillingDesign {
                    ProgressView().controlSize(.small)
                    Text("AI 正在补写").font(Labs.caption)
                }
                if let folder = files?.folder {
                    LabsButton(title: "", symbol: "globe", kind: .icon) { preview = Preview(folder: folder, width: width) }
                        .accessibilityLabel("预览已存版本").help("预览已存版本")
                }
                LabsButton(title: "", symbol: "wand.and.stars", kind: .icon) { retry += 1 }
                    .accessibilityLabel("AI 补写空白").help("AI 补写空白")
                    .disabled(model.fillingDesign || !model.canEdit || model.draft.blocks.isEmpty)
                LabsButton(title: "方案对比", symbol: "rectangle.split.2x1") {
                    guard let project else { return }
                    comparison = Comparison(project: project, draft: model.draft, width: width)
                }.disabled(project == nil || model.draft.blocks.isEmpty)
                LabsButton(title: "保存版本", kind: .primary) { showGenerate = true }
                    .disabled(!model.canEdit || model.draft.blocks.isEmpty)
            }.padding(Labs.radiusS).background(Labs.paper)
            Divider()
            if model.draft.blocks.isEmpty {
                LabsButton(title: "返回白模添加区块") { model.stage = .wireframe }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let project {
                WebsiteLivePreview(input: .init(project: project, draft: model.draft), width: width,
                                   focus: model.selection.block) { id in
                    if model.block(id) != nil { model.select(block: id) }
                }.padding(Labs.radiusS)
            }
        }
        .background(Labs.wash)
        .task(id: [model.project?.id ?? "", String(retry)]) {
            await model.autoFillDesign(retry: retry > 0)
        }
        .onAppear { width = model.viewport }
        .onChange(of: width) { _, next in
            if WebsiteWidths.all.contains(next) { model.viewport = next }
        }
        .sheet(item: $comparison) { input in
            WebsiteDesignComparison(model: model, project: input.project, original: input.draft, width: input.width)
        }
        .sheet(isPresented: $showGenerate) { WebsiteGenerateSheet(model: model) }
        .sheet(item: $preview) { input in
            WebsiteInteractivePreview(folder: input.folder, width: input.width)
        }
        .onChange(of: model.project) { _, _ in comparison = nil; preview = nil }
        .onChange(of: version?.id) { _, _ in preview = nil }
    }
}
