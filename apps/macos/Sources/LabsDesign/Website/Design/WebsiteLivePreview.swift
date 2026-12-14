import LabsWebsiteCore
import LabsWebsiteRender
import SwiftUI

/// 临时站点只供当前预览使用，独立于版本目录。所有文件写完才替换可见站点。
final class WebsitePreviewSite: Sendable {
    let folder: URL
    let project: WebsiteProject
    let notes: [String]

    init(_ draft: WebsiteDraft, project: WebsiteProject) throws {
        self.project = project
        guard let style = SiteStyles.resolve(draft: draft.style, project: project.style) else {
            throw WebsiteError("无法加载预览风格。")
        }
        let assets = try WebsitePipeline.assets(in: project)
        let files = SiteBuilder.preview(draft: draft, style: style, projectName: project.name) { assets[$0] }
        notes = files.notes
        // macOS 的 /var 指向 /private/var。仅规范化系统临时根，子路径仍交给逐层只读检查。
        guard let path = realpath(FileManager.default.temporaryDirectory.path, nil) else {
            throw WebsiteError("无法定位预览临时目录。")
        }
        defer { free(path) }
        folder = URL(fileURLWithPath: String(cString: path), isDirectory: true).appendingPathComponent("website-preview-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try Task.checkCancellation()
            try WebsitePipeline.write(files, to: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    deinit {
        let url = folder
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: url) }
    }
}

struct WebsiteLivePreview: View {
    struct Input: Equatable {
        let project: WebsiteProject
        let draft: WebsiteDraft
    }
    let input: Input
    let width: Int
    var focus: String? = nil
    var select: ((String) -> Void)? = nil
    @State private var site: WebsitePreviewSite?
    @State private var problem: String?
    @State private var external: URL?
    @State private var refreshing = true
    @State private var retry = 0

    var body: some View {
        VStack(spacing: Labs.radiusXS) {
            if let problem {
                HStack {
                    LabsHint(text: problem)
                    LabsButton(title: "重试") { retry += 1 }
                }
            }
            if let site, site.project == input.project {
                if let note = site.notes.first { LabsHint(text: note) }
                GeometryReader { proxy in
                    let zoom = min(1, max(0.1, proxy.size.width / CGFloat(width)))
                    WebsitePreviewWebView(folder: site.folder, external: { external = $0 },
                                          failure: { problem = $0 }, zoom: zoom, focus: focus, select: select)
                        .frame(width: CGFloat(width) * zoom, height: proxy.size.height)
                        .id(site.folder)
                        .frame(maxWidth: .infinity)
                }
                .overlay(alignment: .topTrailing) {
                    if refreshing { LabsBadge(text: "正在更新", tone: .neutral) }
                }
            } else if refreshing {
                ProgressView("正在准备预览").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { Spacer() }
        }
        .task(id: input) { await refresh() }
        .id(retry)
        .alert("打开外部链接", isPresented: Binding(get: { external != nil }, set: { if !$0 { external = nil } }), presenting: external) { url in
            Button("打开") { NSWorkspace.shared.open(url) }
            Button("取消", role: .cancel) {}
        } message: { Text("将在默认浏览器打开 \($0.absoluteString)") }
    }

    private func refresh() async {
        refreshing = true
        problem = nil
        do {
            try await Task.sleep(for: .milliseconds(180))
            let value = input
            let worker = Task.detached(priority: .userInitiated) { try WebsitePreviewSite(value.draft, project: value.project) }
            let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            site = result
        } catch {
            guard !Task.isCancelled else { return }
            problem = "预览更新失败，未替换原画面。 " + error.localizedDescription
        }
        refreshing = false
    }
}
