import AppKit
import LabsProjectStore
import SwiftUI

@MainActor
final class ProjectActions: ObservableObject {
    @Published var bindingProject: Project?
    @Published var pendingRemoval: Project?
    @Published var error: String?

    func chooseProject(library: ProjectLibrary, model: AppModel) {
        guard let url = ProjectDirectoryPanel.choose(title: "打开项目文件夹") else { return }
        if let id = open(url, library: library) { model.route = .project(id) }
    }

    func open(_ url: URL, library: ProjectLibrary) -> String? {
        error = nil
        do { return try library.open(folder: url).manifest.id }
        catch let issue as ProjectStoreError where issue.code == .notAProject {
            error = "这个文件夹不是 Labs Design 项目（缺少 .labs/project.json）"
        } catch let issue { error = issue.localizedDescription }
        return nil
    }

    func chooseReplacement(for project: Project, library: ProjectLibrary) {
        guard let url = ProjectDirectoryPanel.choose(title: "重新定位项目文件夹") else { return }
        relocate(project.id, to: url, library: library)
    }

    func relocate(_ id: String, to url: URL, library: ProjectLibrary) {
        error = nil
        do { try library.relocate(id: id, to: url) }
        catch let issue { error = issue.localizedDescription }
    }

    func remove(_ project: Project, library: ProjectLibrary) {
        do { try library.remove(id: project.id) }
        catch let issue { error = issue.localizedDescription }
    }

    static func reveal(_ folder: URL) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
}

@MainActor
enum ProjectDirectoryPanel {
    static func choose(title: String, parent: URL? = nil, canCreate: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = canCreate
        panel.directoryURL = parent
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct ProjectFolderActions: View {
    let project: Project
    let actions: ProjectActions
    @EnvironmentObject private var library: ProjectLibrary

    var body: some View {
        HStack(spacing: Labs.radiusM) {
            switch project.status {
            case .unbound where project.folderStatus != nil:
                LabsButton(title: "绑定", symbol: "folder.badge.plus") { actions.bindingProject = project }.help("绑定文件夹")
                    .disabled(!library.isAvailable)
            case .missing:
                LabsButton(title: "定位") { actions.chooseReplacement(for: project, library: library) }.help("重新定位项目文件夹")
                LabsButton(title: "移除") { actions.pendingRemoval = project }.help("从列表移除，不删除文件夹")
            default: EmptyView()
            }
        }
    }
}

struct ProjectActionDialogs: ViewModifier {
    @ObservedObject var actions: ProjectActions
    @EnvironmentObject private var library: ProjectLibrary

    func body(content: Content) -> some View {
        content.sheet(item: $actions.bindingProject) { project in
            NewProjectSheet(binding: project)
        }
        .alert("从列表移除项目？", isPresented: showingRemoval, presenting: actions.pendingRemoval) { project in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { actions.remove(project, library: library) }
        } message: { project in
            Text("只从列表移除，不删除文件夹。「\(project.name)」的文件会保留。")
        }
        .alert("项目操作未完成", isPresented: showingError, presenting: actions.error) { _ in
            Button("好", role: .cancel) {}
        } message: { error in Text(error) }
    }

    private var showingRemoval: Binding<Bool> {
        Binding(get: { actions.pendingRemoval != nil }, set: { if !$0 { actions.pendingRemoval = nil } })
    }

    private var showingError: Binding<Bool> {
        Binding(get: { actions.error != nil }, set: { if !$0 { actions.error = nil } })
    }
}

extension ProjectFolderStatus {
    var explanation: String? {
        switch self {
        case .available: nil
        case .readOnly: "此项目由更高版本的 Labs Design 创建，当前仅能读取。"
        case .missing: "找不到项目文件夹。请重新定位，或只从列表移除。"
        case .unbound: "此项目尚未绑定文件夹。绑定后可在这里查看项目文件。"
        }
    }
}
