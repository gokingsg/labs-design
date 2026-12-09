import LabsGraphCore
import LabsProjectStore
import SwiftUI

struct SaveToLibraryButton: View {
    let library: ProjectLibrary?
    let defaultDestination: AssetDestination
    let draft: @Sendable () throws -> AssetDraft
    var report: (String) -> Void = { _ in }
    @State private var saving = false

    private static let title = "保存到素材库"
    private var unavailable: Bool { library?.isAvailable != true }
    private var buttonTitle: String { saving ? "正在保存…" : Self.title }

    var body: some View {
        HStack(spacing: Labs.radiusXS) {
            LabsButton(title: buttonTitle, symbol: saving ? nil : "tray.and.arrow.down", kind: .secondary) { save(defaultDestination) }
                .preference(key: LibrarySaveControlTitle.self, value: buttonTitle)
            if saving { ProgressView().controlSize(.small).accessibilityLabel("正在保存") }
            Menu {
                if case .project = defaultDestination {
                    Button("保存到当前项目") { save(defaultDestination) }
                }
                Button("保存到公共素材库") { save(.library) }
                if let projects = library?.items.filter({ $0.status == .available && .project($0.id) != defaultDestination }),
                   !projects.isEmpty {
                    Menu("保存到其他项目…") {
                        ForEach(projects) { project in
                            Button(project.name) { save(.project(project.id)) }
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.down").font(Labs.caption)
                    .frame(width: Labs.controlHeight, height: Labs.controlHeight)
                    .foregroundStyle(Labs.ink)
                    .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                    .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("选择保存位置")
        }
        .fixedSize()
        .disabled(saving || unavailable)
        .help(unavailable ? "项目存储不可用" : "保存到素材库，可选择保存位置")
    }

    private func save(_ destination: AssetDestination) {
        guard !saving, let library, library.isAvailable else { return }
        saving = true
        Task {
            defer { saving = false }
            do { report(try await LibrarySaveFlow.save(draft, to: destination, library: library)) }
            catch { report(error.localizedDescription) }
        }
    }
}

/// 向承载视图上报已挂载的按钮标签；离屏 AppKit 不会生成完整的 SwiftUI 辅助功能树。
enum LibrarySaveControlTitle: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

@MainActor
enum LibrarySaveFlow {
    static func save(_ makeDraft: @Sendable @escaping () throws -> AssetDraft, to destination: AssetDestination,
                     library: ProjectLibrary) async throws -> String {
        guard library.isAvailable else { throw ProjectLibrary.unavailable }
        let name: String?
        switch destination {
        case .library: name = nil
        case .project(let id): name = try library.folder(id).manifest.name
        }
        let draft = try await Task.detached(priority: .userInitiated, operation: makeDraft).value
        let result = try await library.save(draft, to: destination)
        if let name { return result.alreadyExisted ? "已在「\(name)」的素材中" : "已保存到「\(name)」的素材" }
        return result.alreadyExisted ? "已在公共素材库中" : "已保存到公共素材库"
    }
}

/// 预览窗与运行历史共用的存档草稿适配；沿用导出原图的路径校验。
struct CanvasAssetSaveContext {
    let library: ProjectLibrary?
    let projectID: String?
    let workflow: String
    let nodeID: String
    let mock: Bool
    var sourceProjectID: String? = nil
    var titles: [String?] = []

    static func candidateTitles(_ result: JSONValue?) -> [String?] {
        let titles = result?["titles"]?.arrayValue ?? []
        return (result?["candidates"]?.arrayValue ?? []).enumerated().map { index, candidate in
            if candidate["role"] == "foreground" { return "前景图" }
            if candidate["role"] == "background" { return "背景图" }
            return (titles.indices.contains(index) ? titles[index].stringValue : nil) ?? candidate["title"]?.stringValue
        }
    }

    func button(history: URL, runID: String, filename: String, title: String?, report: @escaping (String) -> Void) -> SaveToLibraryButton {
        let origin = AssetOrigin.canvasRun(projectID: sourceProjectID ?? projectID ?? "unassigned", workflow: workflow,
                                           runID: runID, nodeID: nodeID)
        let mock = mock
        return SaveToLibraryButton(library: library, defaultDestination: projectID.map(AssetDestination.project) ?? .library, draft: {
            guard let file = CanvasBodyArchiveFile.file(filename, id: runID, history: history) else {
                throw CanvasFileError("存档中没有可保存的文件。")
            }
            let mime = try SafeName.mediaType(forExtension: file.pathExtension).mime
            let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return AssetDraft(payload: .file(file), mime: mime,
                              suggestedName: name.isEmpty ? file.deletingPathExtension().lastPathComponent : name,
                              origin: origin, mock: mock)
        }, report: report)
    }
}
