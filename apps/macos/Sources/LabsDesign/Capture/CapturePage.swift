import AppKit
import LabsProjectStore
import LabsWebCapture
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
struct CapturePage: View {
    @Environment(\.captureServices) private var services
    @EnvironmentObject private var library: ProjectLibrary
    let projectID: String?

    var body: some View {
        CaptureWorkspace(projectID: projectID, library: library, services: services, dataRoot: CanvasDataDirectory.live)
    }
}

@MainActor
struct CaptureWorkspace: View {
    @ObservedObject private var library: ProjectLibrary
    @StateObject private var model: CaptureModel
    @State private var projectSelection: String?
    @State private var browser: CaptureBrowser?
    @State private var assets: AssetSheet?
    @State private var confirmation: Confirmation?
    @State private var showHelp = false
    @State private var delivering = false
    @State private var notice: String?
    @State private var problem: String?
    private let projectID: String?
    private let dataRoot: URL?
    private let initialViewport: CaptureViewport?

    init(projectID: String?, library: ProjectLibrary, services: CaptureServices?, dataRoot: URL?,
         model: CaptureModel? = nil, browser: CaptureBrowser? = nil, initialViewport: CaptureViewport? = nil) {
        self.projectID = projectID; self.library = library; self.dataRoot = dataRoot; self.initialViewport = initialViewport
        _model = StateObject(wrappedValue: model ?? CaptureModel(services: services))
        _projectSelection = State(initialValue: projectID)
        _browser = State(initialValue: browser)
    }

    private struct AssetSheet: Identifiable {
        let id = UUID()
        let catalog: CaptureAssetCatalog
        let projectID: String?
    }

    private struct Confirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let button: String
        var destructive = false
        let action: () -> Void
    }

    private var selectedProject: ProjectLibrary.Item? { library.items.first { $0.id == projectSelection } }
    private var scope: CaptureScope? {
        if let projectSelection {
            guard let selectedProject, selectedProject.status != .missing, let root = selectedProject.root else { return nil }
            return .init(location: .project(root: root), projectID: projectSelection, writable: selectedProject.status == .available)
        }
        return dataRoot.map { .init(location: .unassigned(root: $0), projectID: nil, writable: true) }
    }

    var body: some View {
        PageScaffold {
            LabsToolbar(title: "网页抓取", subtitle: "把公开网页抓成可编辑图层与素材") {
                if model.services?.isPreview == true { LabsBadge(text: "示意数据", tone: .accent) }
                if browser != nil {
                    LabsButton(title: "返回抓取记录", symbol: "chevron.left", action: closeBrowser).disabled(model.running)
                } else {
                    LabsButton(title: "首次使用", symbol: "questionmark.circle", kind: .quiet) { showHelp = true }
                }
                Menu {
                    Button("刷新抓取记录") { Task { await model.reload() } }.disabled(browser != nil || model.running)
                    Button("清除浏览器数据…", role: .destructive, action: confirmClearBrowser)
                        .disabled(browser != nil || model.running || delivering || model.services == nil)
                } label: {
                    Image(systemName: "ellipsis.circle").font(Labs.title).foregroundStyle(Labs.ink)
                        .frame(width: Labs.controlHeight, height: Labs.controlHeight)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("网页抓取菜单")
            }
        } content: {
            if let browser {
                CaptureBrowserPanel(browser: browser, model: model) { record in
                    guard !model.running else { return }
                    closeBrowser()
                    Task { await model.reload(preferredID: record.id) }
                }
            } else {
                workspace
            }
        }
        .task(id: scope) { await model.setScope(scope) }
        .onChange(of: projectID) { old, new in
            if projectSelection == old { projectSelection = new }
        }
        .task {
            guard model.services?.bridge != nil, model.services?.delivery == nil else { return }
            while !Task.isCancelled {
                model.refreshBridge()
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
            }
        }
        .sheet(item: $assets) { sheet in
            CaptureAssetPicker(catalog: sheet.catalog, defaultProjectID: sheet.projectID, library: library, model: model) { text in
                notice = text
            }
        }
        .sheet(isPresented: $showHelp) { CaptureHelp(pluginDirectory: model.services?.pluginDirectory) }
        .alert(item: $confirmation) { item in
            let primary: Alert.Button = item.destructive ? .destructive(Text(item.button), action: item.action) : .default(Text(item.button), action: item.action)
            return Alert(title: Text(item.title), message: Text(item.message), primaryButton: primary, secondaryButton: .cancel(Text("取消")))
        }
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            entry
            CaptureRunNotice(model: model)
            if let problem { banner(problem, error: true) { self.problem = nil } }
            if let notice { banner(notice, error: false) { self.notice = nil } }
            if let error = model.historyError { banner(error, error: true) }
            if model.loadingHistory && model.rows.isEmpty {
                ProgressView("正在读取抓取记录").font(Labs.caption).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.rows.isEmpty {
                if model.historyError == nil { empty }
            } else {
                HStack(alignment: .top, spacing: Labs.gridGap) {
                    history.frame(width: Labs.cardWidth)
                    Divider()
                    if let detail = model.detail {
                        CaptureDetailPane(detail: detail, bridgeState: model.bridgeState, queuedID: model.queuedID,
                                          deliveryResult: model.deliveryResult(for: detail), initialViewport: initialViewport,
                                          pluginDirectory: model.services?.pluginDirectory,
                                          canSend: model.canSendToFigma, busy: delivering, openSource: { confirmOpen(detail) },
                                          chooseAssets: { chooseAssets(detail) }, export: { export(detail) }, send: { send(detail) })
                            .id(detail.manifest.id)
                    } else if let error = model.detailError {
                        Text(error).font(Labs.caption).foregroundStyle(Labs.error).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ProgressView("正在读取详情").font(Labs.caption).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: Labs.contentMaxWidth + Labs.pagePadding * 2, maxHeight: .infinity, alignment: .topLeading)
        .padding(Labs.pagePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var entry: some View {
        LabsPanel(tinted: true) {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                Text("网页地址").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                HStack(spacing: Labs.radiusM) {
                    LabsTextField(placeholder: "粘贴网址，例如 example.com", text: $model.address, symbol: "link")
                        .accessibilityLabel("网页地址").onSubmit(openBrowser)
                    LabsButton(title: "打开网页", symbol: "globe", action: openBrowser)
                    LabsButton(title: "直接抓取", symbol: "viewfinder", kind: .primary) {
                        resetFeedback()
                        model.startQuick()
                    }.disabled(scope?.writable != true)
                }.disabled(model.services == nil || model.running || delivering)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Labs.gridGap) { sizes; Spacer(minLength: Labs.radiusS); options }
                    VStack(alignment: .leading, spacing: Labs.radiusM) { sizes; options }
                }.disabled(model.running || delivering)
            }
            if model.services == nil {
                LabsHint(text: "网页抓取服务尚未接入。")
            } else if let selectedProject, selectedProject.status == .readOnly {
                LabsHint(text: "当前项目为只读，可以查看历史记录；抓取请切换到可写位置。", symbol: "lock")
            } else if scope == nil {
                LabsHint(text: "抓取位置不可用，请检查项目文件夹或更改归属。", symbol: "exclamationmark.circle")
            }
        }
    }

    private var sizes: some View {
        LabsSegmented(items: CaptureSizes.allCases, label: { $0.title }, selection: $model.sizes)
            .accessibilityLabel("抓取尺寸：桌面 1440，移动端 375")
    }

    private var options: some View {
        HStack(spacing: Labs.gridGap) {
            Toggle("执行网页脚本", isOn: $model.scripts).toggleStyle(.switch).controlSize(.small).tint(Labs.link)
                .help("关闭时静态抓取，不执行网页动态内容")
            Picker("归属", selection: $projectSelection) {
                Text("不归属项目").tag(nil as String?)
                if let projectSelection, selectedProject == nil {
                    Text("当前项目（未绑定文件夹）").tag(Optional(projectSelection))
                }
                ForEach(library.items) { item in
                    Text(item.id == projectID ? "当前项目 · \(item.name)" : item.name).tag(Optional(item.id))
                }
            }.fixedSize()
        }.font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: true, vertical: false)
    }

    private var empty: some View {
        LabsPanel {
            LabsEmpty(symbol: "globe", title: "还没有抓取记录",
                      detail: "输入公开网页地址，直接抓取，或打开网页后抓取当前页。",
                      actionTitle: "填入示例网址") { model.address = CaptureModel.exampleURL }
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            LabsSectionHeader("抓取记录", subtitle: selectedProject?.name ?? "不归属项目") {
                LabsBadge(text: "\(model.rows.count) 条")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Labs.radiusXS) {
                    ForEach(model.rows) { row in historyRow(row) }
                }
            }
        }
    }

    private func historyRow(_ row: CaptureHistoryRow) -> some View {
        Button { Task { await model.select(row) } } label: {
            HStack(alignment: .top, spacing: Labs.radiusM) {
                CaptureImage(url: row.thumbnail).frame(width: Labs.controlHeight * 2, height: Labs.listRowHeight)
                    .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(row.record.title.isEmpty ? row.domain : row.record.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                    Text(row.domain).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
                    Text(row.record.capturedAt.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().locale(Locale(identifier: "zh_CN"))))
                        .font(Labs.micro).foregroundStyle(Labs.muted)
                    HStack(spacing: Labs.radiusXS) {
                        ForEach(row.record.views, id: \.self) { LabsBadge(text: $0.title) }
                        if row.record.status == .partial { LabsBadge(text: "部分完成", tone: .warning) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(Labs.radiusM)
                .background(model.selectedID == row.id ? Labs.active : Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                .contentShape(Rectangle())
        }.buttonStyle(LabsPlainPressStyle())
            .accessibilityAddTraits(model.selectedID == row.id ? .isSelected : [])
            .contextMenu {
                Button("在访达中显示") {
                    if let folder = row.folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }.disabled(row.folder == nil)
                Button("移到废纸篓…", role: .destructive) { confirmTrash(row) }
                    .disabled(scope?.writable != true || delivering || model.running)
            }
    }

    private func banner(_ message: String, error: Bool, dismiss: (() -> Void)? = nil) -> some View {
        HStack(alignment: .top) {
            Image(systemName: error ? "exclamationmark.circle" : "checkmark.circle")
            Text(message).textSelection(.enabled)
            Spacer(minLength: Labs.radiusXS)
            if let dismiss {
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("关闭提示")
            }
        }.font(Labs.caption).foregroundStyle(error ? Labs.error : Labs.success)
            .padding(Labs.radiusM).background(error ? Labs.errorSoft : Labs.successSoft, in: RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private func openBrowser() {
        guard !model.running, !delivering, model.services != nil, let url = model.urlForBrowser() else { return }
        let browser = CaptureBrowser(dataStore: CaptureBrowser.persistentStore(), scripts: model.scripts)
        self.browser = browser
        browser.open(url)
    }

    private func closeBrowser() {
        browser?.stop()
        browser = nil
        model.closeBrowser()
    }

    private func confirmClearBrowser() {
        confirmation = .init(title: "清除浏览器数据？", message: "将清除网页抓取内置浏览器的登录状态、缓存和网站数据。已保存的抓取不受影响。",
                             button: "清除数据", destructive: true) {
            delivering = true
            resetFeedback()
            Task {
                await CaptureBrowser.persistentStore().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
                notice = "已清除内置浏览器数据。"
                delivering = false
            }
        }
    }

    private func confirmTrash(_ row: CaptureHistoryRow) {
        guard let scope else { return }
        let title = row.record.title.isEmpty ? row.domain : row.record.title
        confirmation = .init(title: "将抓取移到废纸篓？", message: "「\(title)」将从抓取记录中移除，已存入素材库的文件不受影响。",
                             button: "移到废纸篓", destructive: true) {
            perform { try await model.trash(row, in: scope); notice = "已移到废纸篓。" }
        }
    }

    private func confirmOpen(_ detail: CaptureDetail) {
        let input = detail.manifest.finalURL.isEmpty ? detail.manifest.url : detail.manifest.finalURL
        guard let url = URL(string: input), let safe = try? CaptureBrowser.allowedURL(url) else { problem = "来源网址无效或不允许打开。"; return }
        confirmation = .init(title: "在系统浏览器中打开？", message: safe.absoluteString, button: "打开网页") {
            if !NSWorkspace.shared.open(safe) { problem = "无法打开系统浏览器。" }
        }
    }

    private func chooseAssets(_ detail: CaptureDetail) {
        let project = scope?.projectID
        perform {
            let catalog = await Task.detached(priority: .userInitiated) { CaptureAssetCatalog.load(detail) }.value
            assets = .init(catalog: catalog, projectID: project)
        }
    }

    private func export(_ detail: CaptureDetail) {
        let panel = NSSavePanel()
        panel.title = "导出 Figma 图层包"
        panel.prompt = "导出"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = SafeName.sanitize(detail.manifest.title.isEmpty ? "网页抓取" : detail.manifest.title) + ".zip"
        if detail.isExample { panel.message = "示意数据，不是真实抓取结果。" }
        delivering = true
        Task {
            let response = await panel.begin()
            delivering = false
            guard response == .OK, let destination = panel.url else { return }
            perform { try await model.export(detail, to: destination); notice = "已导出图层包：\(destination.lastPathComponent)" }
        }
    }

    private func send(_ detail: CaptureDetail) {
        resetFeedback()
        do { try model.sendToFigma(detail) }
        catch { problem = "无法发送到 Figma：\(error.localizedDescription)" }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !delivering else { return }
        delivering = true
        resetFeedback()
        Task {
            defer { delivering = false }
            do { try await operation() }
            catch { problem = error.localizedDescription }
        }
    }

    private func resetFeedback() { notice = nil; problem = nil }
}

struct CaptureRunNotice: View {
    @ObservedObject var model: CaptureModel
    var body: some View {
        if let stage = model.stage {
            HStack(spacing: Labs.radiusM) {
                ProgressView().controlSize(.small)
                Text(model.cancelling ? "正在取消抓取" : stage.text).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Spacer()
                LabsButton(title: "取消", action: model.cancel).disabled(!model.canCancel)
            }.padding(Labs.radiusM).background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                .accessibilityElement(children: .contain)
        } else if let failure = model.failure {
            HStack(spacing: Labs.radiusM) {
                Image(systemName: "exclamationmark.circle")
                Text(failure).textSelection(.enabled)
                Spacer()
                if model.canRetry { LabsButton(title: "重试") { model.retry() } }
            }.font(Labs.caption).foregroundStyle(Labs.error).padding(Labs.radiusM)
                .background(Labs.errorSoft, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        }
    }
}
