import ImageIO
import LabsProjectStore
import SwiftUI
import UniformTypeIdentifiers

struct AssetPickerSheet: View {
    enum Tab: String, CaseIterable {
        case current = "本项目素材", other = "其他项目", library = "公共素材库"
    }

    @ObservedObject var library: ProjectLibrary
    let projectID: String?
    let existingCount: Int
    let apply: ([AssetReference]) async throws -> Void
    @State private var tab: Tab
    @State private var selection: [AssetReference]
    @State private var otherProjectID: String?
    @State private var search = ""
    @State private var source: AssetPickerSource = .all
    @State private var snapshot: Snapshot?
    @State private var applying = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(library: ProjectLibrary, projectID: String?, existingCount: Int, initialTab: Tab = .current,
         initialOtherProjectID: String? = nil, initialSelection: [AssetReference] = [],
         apply: @escaping ([AssetReference]) async throws -> Void) {
        self.library = library; self.projectID = projectID; self.existingCount = existingCount; self.apply = apply
        _tab = State(initialValue: initialTab)
        _otherProjectID = State(initialValue: initialOtherProjectID)
        _selection = State(initialValue: initialSelection)
    }

    private struct Key: Equatable {
        let projectID: String?
        let tab: Tab
        let destination: AssetDestination?
        let revision: Int
        let projects: [ProjectLibrary.Item]
    }
    private struct Snapshot {
        let key: Key
        let result: Result<AssetPickerFlow.Listing, Error>
    }

    private var projects: [ProjectLibrary.Item] { library.items.filter { $0.id != projectID && $0.status == .available } }
    private var otherID: String? { projects.first { $0.id == otherProjectID }?.id }
    private var destination: AssetDestination? {
        switch tab {
        case .current: projectID.map(AssetDestination.project)
        case .other: projectID == nil ? nil : otherID.map(AssetDestination.project)
        case .library: .library
        }
    }
    private var room: Int { AssetPickerFlow.remaining(existingCount) }

    var body: some View {
        let key = Key(projectID: projectID, tab: tab, destination: destination, revision: library.assetRevision, projects: library.items)
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack {
                Text("从项目素材选择").font(Labs.title)
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                LabsSegmented(items: Tab.allCases, label: \.rawValue, selection: $tab)
                Spacer()
                HStack(spacing: Labs.radiusS) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Labs.muted)
                    TextField("按名称搜索", text: $search).textFieldStyle(.plain).accessibilityLabel("按名称搜索")
                    if !search.isEmpty { LabsButton(title: "清除", symbol: "xmark", kind: .quiet) { search = "" } }
                }
                .font(Labs.body).padding(.horizontal, Labs.radiusM)
                .frame(width: Labs.searchWidth, height: Labs.controlHeight)
                .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            }
            LabsSegmented(items: AssetPickerSource.allCases, label: \.rawValue, selection: $source)
                .accessibilityLabel("素材来源")
            if tab == .other, projectID != nil, !projects.isEmpty {
                Menu {
                    ForEach(projects) { project in Button(project.name) { otherProjectID = project.id } }
                } label: { Label(projects.first { $0.id == otherID }?.name ?? "选择其他项目", systemImage: "folder") }
                    .fixedSize().accessibilityLabel("选择其他项目")
            }
            content(for: key)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            if let problem { Text(problem).font(Labs.caption).foregroundStyle(Labs.error).textSelection(.enabled) }
            HStack {
                Text(room == 0 ? "图片节点最多使用 6 张图，请先移除一张。" : "还可添加 \(room) 张参考图")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                Spacer()
                if applying { ProgressView().controlSize(.small).accessibilityLabel("正在添加") }
                LabsButton(title: "添加所选（\(selection.count)）", kind: .primary) { add() }
                    .disabled(selection.isEmpty || selection.count > room || !canAdd(key))
            }
        }
        .padding(Labs.pagePadding).frame(width: Labs.sheetWidth, height: Labs.settingsHeight)
        .foregroundStyle(Labs.ink).background(Labs.paper)
        .disabled(applying).interactiveDismissDisabled(applying)
        .onChange(of: projectID) { _, _ in selection = []; problem = nil }
        .task(id: key) {
            do {
                let listing = try await AssetPickerFlow.load(key.destination, into: key.projectID, library: library)
                if !Task.isCancelled { snapshot = Snapshot(key: key, result: .success(listing)) }
            } catch {
                if !Task.isCancelled { snapshot = Snapshot(key: key, result: .failure(error)) }
            }
        }
    }

    private func canAdd(_ key: Key) -> Bool {
        guard (projectID != nil || tab == .library), snapshot?.key == key, case .success? = snapshot?.result else { return false }
        return true
    }

    @ViewBuilder private func content(for key: Key) -> some View {
        if !library.isAvailable {
            message("项目存储不可用")
        } else if projectID == nil, tab != .library {
            message("请先在画布工具栏选择一个项目")
        } else if let snapshot, snapshot.key == key {
            switch snapshot.result {
            case .failure(let error):
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text(error.localizedDescription).font(Labs.body).foregroundStyle(Labs.error).textSelection(.enabled)
                    if error is AssetPickerFlow.ProjectFolderIssue {
                        LabsHint(text: "在「我的项目」里为它绑定或重新定位文件夹")
                    }
                }.padding(.top, Labs.radiusM)
            case .success(let listing):
                if let destination, let collection = listing.collection {
                    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
                    let records = listing.records.filter {
                        source.matches($0.origin) && (query.isEmpty || $0.name.localizedStandardContains(query))
                    }
                    if !records.isEmpty { grid(records, from: destination, collection: collection, revision: key.revision) }
                    else if listing.records.isEmpty, tab == .current {
                        message("当前项目没有图片素材。在运行结果预览窗点“保存到素材库”，或在资产 › 素材中导入")
                    } else { message(listing.records.isEmpty ? "这里还没有图片素材" : "没有符合条件的素材") }
                } else {
                    message(projects.isEmpty ? "没有可用的其他项目" : "请先选择一个其他项目")
                }
            }
        } else {
            ProgressView("正在读取素材…").controlSize(.small).padding(.top, Labs.radiusM)
        }
    }

    private func grid(_ records: [AssetRecord], from destination: AssetDestination,
                      collection: AssetCollection, revision: Int) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.coverHeight), spacing: Labs.radiusM)], spacing: Labs.radiusM) {
                ForEach(records) { record in
                    let reference = AssetReference(destination: destination, assetID: record.id)
                    let selected = selection.contains(reference)
                    AssetTile(record: record, collection: collection, revision: revision, selected: selected,
                              atLimit: !selected && selection.count >= room) {
                        problem = nil
                        if selected { selection.removeAll { $0 == reference } }
                        else if selection.count < room { selection.append(reference) }
                    }
                }
            }.padding(Labs.radiusXS)
        }.id(destination)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(Labs.body).foregroundStyle(Labs.muted).padding(.top, Labs.radiusM)
    }

    private func add() {
        guard !applying else { return }
        applying = true; problem = nil
        let selected = selection
        Task {
            defer { applying = false }
            do {
                try await apply(selected)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

enum AssetPickerSource: String, CaseIterable {
    case all = "全部", run = "运行产出", upload = "上传", reference = "引用", legacy = "迁入"

    func matches(_ origin: AssetOrigin) -> Bool {
        switch origin {
        case .canvasRun, .website: self == .all || self == .run
        case .upload, .capture: self == .all || self == .upload
        case .reference: self == .all || self == .reference
        case .legacyImport: self == .all || self == .legacy
        }
    }
}

@MainActor
enum AssetPickerFlow {
    struct Listing: Sendable { let collection: AssetCollection?; let records: [AssetRecord] }
    struct ProjectFolderIssue: LocalizedError {
        let reason: Error
        var errorDescription: String? { reason.localizedDescription }
    }

    static let limit = 6
    static func remaining(_ existing: Int) -> Int { max(0, limit - existing) }

    static func load(_ destination: AssetDestination?, into projectID: String?, library: ProjectLibrary) async throws -> Listing {
        guard library.isAvailable else { throw ProjectLibrary.unavailable }
        try checkSource(destination, into: projectID)
        let current = try currentCollection(projectID, library: library)
        let collection = try destination.map { try library.collection($0) }
        let isCurrent = destination != nil && destination == projectID.map(AssetDestination.project)
        return try await Task.detached(priority: .utility) {
            if let current {
                // 也检查已缓存的文件夹，避免项目在打开选择器前被移走仍显示为可用。
                do { _ = try current.root.checkResourceIsReachable() }
                catch {
                    throw ProjectFolderIssue(reason: ProjectStoreError(.missingFolder, "找不到项目文件夹：\(current.root.path)"))
                }
            }
            do {
                return Listing(collection: collection, records: try collection?.records().filter { $0.kind == .image } ?? [])
            } catch {
                if isCurrent { throw ProjectFolderIssue(reason: error) }
                throw error
            }
        }.value
    }

    static func materialize(_ references: [AssetReference], into projectID: String?, existingCount: Int,
                            library: ProjectLibrary) async throws -> [PickedImage] {
        guard references.count <= remaining(existingCount) else {
            throw CanvasFileError("图片节点最多使用 6 张图，请先移除一张。")
        }
        for reference in references { try checkSource(reference.destination, into: projectID) }
        let current = try currentCollection(projectID, library: library)
        var picks: [PickedImage] = []
        for reference in references {
            let source = try library.collection(reference.destination)
            let record = try await Task.detached(priority: .userInitiated) {
                guard let record = try source.record(id: reference.assetID), record.trashedAt == nil, record.kind == .image else {
                    throw CanvasFileError("所选素材不可用，请重新选择。")
                }
                return record
            }.value
            if let projectID, let current, reference.destination != .project(projectID) {
                let result = try await library.importReference(reference, into: projectID)
                picks.append(.init(destination: result.destination, record: result.record, collection: current))
            } else {
                picks.append(.init(destination: reference.destination, record: record, collection: source))
            }
        }
        return picks
    }

    private static func checkSource(_ destination: AssetDestination?, into projectID: String?) throws {
        if projectID == nil, case .project? = destination { throw CanvasFileError("请先在画布工具栏选择一个项目") }
    }

    private static func currentCollection(_ projectID: String?, library: ProjectLibrary) throws -> AssetCollection? {
        guard let projectID else { return nil }
        do { return try library.folder(projectID).assets }
        catch { throw ProjectFolderIssue(reason: error) }
    }

}

/// 最终使用的集合和记录。跨项目选择时，这里指向项目内的副本，不再指向来源。
struct PickedImage: Sendable {
    let destination: AssetDestination
    let record: AssetRecord
    let collection: AssetCollection

    var reference: AssetReference { .init(destination: destination, assetID: record.id) }

    func dataURL() throws -> String {
        let data = try AssetPickerImage.bytes(record, in: collection)
        return "data:\(record.mime);base64,\(data.base64EncodedString())"
    }
}

/// 引用只接受受支持的小型图片，不相信登记表的类型或文件大小。
enum AssetPickerImage {
    static func bytes(_ record: AssetRecord, in collection: AssetCollection) throws -> Data {
        let file = try collection.fileURL(for: record)
        let limit = 15 * 1024 * 1024
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= limit, let chunk = try handle.read(upToCount: min(1_048_576, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
        }
        guard !data.isEmpty, data.count <= limit else { throw CanvasFileError("项目素材文件缺失或大小不受支持。") }
        guard let image = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(image), UTType(type as String)?.preferredMIMEType == record.mime else {
            throw CanvasFileError("项目素材不是有效的图片。")
        }
        return data
    }
}
