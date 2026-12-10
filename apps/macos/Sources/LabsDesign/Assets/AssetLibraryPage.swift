import AppKit
import LabsProjectStore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct AssetsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: ProjectLibrary
    @State private var selection: AssetLibrarySelection
    @State private var showsTrash: Bool
    @State private var kind = AssetLibraryKind.all
    @State private var origin = AssetLibraryOrigin.all
    @State private var query = ""
    @State private var snapshot: AssetLibrarySnapshot?
    @State private var busy = false
    @State private var dropTargeted = false
    @State private var sheet: Sheet?
    @State private var confirmation: Confirmation?

    init(selection: AssetLibrarySelection = .init(), showsTrash: Bool = false) {
        _selection = State(initialValue: selection)
        _showsTrash = State(initialValue: showsTrash)
    }

    private var scope: AssetLibraryScope { .init(destination: model.assetScope, showsTrash: showsTrash) }
    private var items: [AssetLibraryEntry] {
        snapshot?.filtered(scope: scope, kind: kind, origin: origin, search: query) ?? []
    }
    private var currentProject: ProjectLibrary.Item? {
        guard case let .project(id)? = scope.destination else { return nil }
        return library.items.first { $0.id == id }
    }
    private var canImport: Bool {
        library.isAvailable && (scope.destination.map { AssetLibraryAccess.canWrite($0, in: library) } ?? true)
    }
    private var purgeCutoff: Date { Date().addingTimeInterval(-30 * 24 * 60 * 60) }
    private var hasExpired: Bool {
        let cutoff = purgeCutoff
        return snapshot?.entries.contains { entry in
            entry.record.trashedAt.map { $0 < cutoff } == true && AssetLibraryAccess.canWrite(entry.owner.destination, in: library)
        } == true
    }

    private struct ReadKey: Equatable {
        let revision: Int
        let items: [ProjectLibrary.Item]
        let busy: Bool
    }

    private enum Sheet {
        case importFiles([URL], AssetDestination)
        case report(String, [String])
    }

    private struct Confirmation {
        let title: String
        let actionTitle: String
        let message: String
        let action: () -> Void
    }

    var body: some View {
        let rows = items
        let visible = rows.map(\.id)
        let selected = rows.filter { selection.ids.contains($0.id) }
        PageContainer {
            LabsToolbar(title: "素材", subtitle: "共 \(snapshot?.activeCount ?? 0) 个 · 来自 \(snapshot?.projectCount ?? 0) 个项目与公共素材库") {
                if library.isAvailable {
                    LabsTextField(placeholder: "搜索素材", text: $query).frame(width: Labs.searchWidth)
                    if scope == .trash, hasExpired {
                        LabsButton(title: "清理", symbol: "trash", action: confirmPurge).disabled(busy).help("清空 30 天前移到废纸篓的素材")
                    }
                    if canImport { LabsButton(title: "导入", symbol: "plus", kind: .primary, action: openPanel).disabled(busy) }
                }
            }
        } content: {
            if !library.isAvailable {
                LabsEmpty(symbol: "externaldrive.badge.exclamationmark", title: "项目存储不可用",
                          detail: library.problem ?? "当前无法访问项目和公共素材库。")
                    .padding(Labs.pagePadding)
            } else {
                HStack(spacing: 0) {
                    scopes
                    rule
                    VStack(spacing: 0) {
                        filters
                        grid(rows, visible: visible)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !selected.isEmpty {
                        rule
                        inspector(selected)
                    }
                }
            }
        }
        .task(id: ReadKey(revision: library.assetRevision, items: library.items, busy: busy)) {
            guard !busy else { return }
            let result = await AssetLibraryAccess.load(library)
            if !Task.isCancelled { snapshot = result }
        }
        .onChange(of: scope) { _, _ in selection = .init() }
        .onChange(of: visible) { _, ids in selection.retain(ids) }
        .onChange(of: model.assetScope) { _, destination in if destination != nil { showsTrash = false } }
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } })) {
            Group {
                switch sheet {
                case let .importFiles(urls, destination):
                    AssetLibraryImportSheet(count: urls.count, target: destination, options: destinations) { target in
                        perform {
                            let report = await AssetLibraryAccess.importFiles(urls, to: target, in: library)
                            present(report.summary, report.failures)
                        }
                    } cancel: { sheet = nil }
                case let .report(title, details):
                    AssetLibraryMessage(title: title, details: details) { sheet = nil }
                case nil: EmptyView()
                }
            }.disabled(busy).interactiveDismissDisabled(busy)
        }
        .alert(confirmation?.title ?? "确认操作", isPresented: Binding(get: { confirmation != nil }, set: {
            if !$0 { confirmation = nil }
        }), presenting: confirmation) { confirmation in
            Button(confirmation.actionTitle, role: .destructive, action: confirmation.action)
            Button("取消", role: .cancel) {}
        } message: { confirmation in Text(confirmation.message) }
    }

    private var rule: some View { Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth) }

    private var scopes: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                scopeRow("全部", symbol: "square.grid.2x2", value: .all)
                // 用户建议（2026-12-09）：分成公共素材库与项目素材库两类，层级更清楚。
                Divider().padding(.vertical, 6)
                scopeRow(AssetLibraryAccess.publicName, symbol: "tray", value: .collection(.library))
                scopeHeader("项目素材库")
                if library.items.isEmpty {
                    Text("还没有项目").font(Labs.caption).foregroundStyle(Labs.muted).padding(.horizontal, 8).padding(.vertical, 4)
                }
                ForEach(library.items) { item in
                    scopeRow(item.name, symbol: "folder", value: .collection(.project(item.id)), status: AssetLibraryAccess.status(item)?.label)
                }
                Divider().padding(.vertical, 6)
                scopeRow("废纸篓", symbol: "trash", value: .trash)
            }.padding(12)
        }
        .frame(width: Labs.assetLibraryScopeWidth)
        .frame(maxHeight: .infinity)
        .background(Labs.sidebar)
    }

    private func scopeHeader(_ title: String) -> some View {
        Text(title).font(Labs.groupLabel).foregroundStyle(Labs.muted)
            .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func scopeRow(_ name: String, symbol: String, value: AssetLibraryScope, status: String? = nil) -> some View {
        Button {
            showsTrash = value == .trash
            model.assetScope = value.destination
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol).foregroundStyle(Labs.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).foregroundStyle(Labs.ink).lineLimit(1)
                    if let status { Text(status).font(Labs.micro).foregroundStyle(Labs.warning) }
                }
            }.font(Labs.bodyMedium).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                .background(scope == value ? Labs.active : Labs.clear, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                .contentShape(Rectangle())
        }.buttonStyle(LabsTabStyle())
            .help(status.map { "\(name) · \($0)" } ?? name)
            .accessibilityAddTraits(scope == value ? .isSelected : [])
    }

    private var filters: some View {
        HStack(spacing: 12) {
            Picker("类型", selection: $kind) {
                ForEach(AssetLibraryKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("来源", selection: $origin) {
                ForEach(AssetLibraryOrigin.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Spacer(minLength: 0)
        }.pickerStyle(.menu).fixedSize(horizontal: false, vertical: true)
            .font(Labs.caption).foregroundStyle(Labs.muted)
            .padding(.horizontal, Labs.pagePadding).padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
    }

    private func grid(_ rows: [AssetLibraryEntry], visible: [AssetReference]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let currentProject, currentProject.status == .missing {
                    LabsEmpty(symbol: "folder.badge.questionmark", title: "找不到文件夹", detail: AssetLibraryAccess.status(currentProject)?.detail ?? "")
                } else if scope.destination != nil, currentProject == nil, case .project? = scope.destination {
                    LabsEmpty(symbol: "folder.badge.questionmark", title: "找不到文件夹", detail: "此项目不在已打开的项目列表中。")
                } else {
                    if let currentProject, currentProject.status == .readOnly, let status = AssetLibraryAccess.status(currentProject) {
                        LabsHint(text: status.detail, symbol: "lock")
                    }
                    if let snapshot {
                        let errors = snapshot.errors.filter { scope.destination == nil || scope.destination == $0.key }
                        ForEach(errors.sorted(by: { destinationName($0.key) < destinationName($1.key) }), id: \.key) { destination, error in
                            LabsHint(text: "\(destinationName(destination))：\(error)", symbol: "exclamationmark.triangle")
                        }
                        if rows.isEmpty { empty(snapshot) }
                        else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.assetLibraryTileWidth), spacing: Labs.gridGap)],
                                      alignment: .leading, spacing: Labs.gridGap) {
                                ForEach(rows) { entry in
                                    AssetLibraryTile(entry: entry, selected: selection.ids.contains(entry.id), revision: library.assetRevision) {
                                        let flags = NSApp.currentEvent?.modifierFlags ?? []
                                        selection.select(entry.id, ordered: visible, command: flags.contains(.command), shift: flags.contains(.shift))
                                    }
                                }
                            }
                        }
                    } else {
                        ProgressView("正在读取素材…").font(Labs.caption).padding(.vertical, Labs.pagePadding)
                    }
                }
            }.padding(Labs.pagePadding).frame(maxWidth: Labs.contentMaxWidth, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Labs.paper)
        .overlay {
            if dropTargeted {
                Rectangle().strokeBorder(Labs.link, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(4).allowsHitTesting(false)
            }
        }
        .onDrop(of: canImport && !busy ? [UTType.fileURL] : [], isTargeted: $dropTargeted, perform: acceptDrop)
    }

    @ViewBuilder private func empty(_ snapshot: AssetLibrarySnapshot) -> some View {
        if scope == .trash, !snapshot.entries.contains(where: { $0.record.trashedAt != nil }) {
            LabsEmpty(symbol: "trash", title: "废纸篓为空", detail: "移到废纸篓的素材会显示在这里。")
        } else if scope == .all, snapshot.activeCount == 0, snapshot.errors.isEmpty {
            LabsEmpty(symbol: "photo.on.rectangle", title: "还没有素材",
                      detail: "在专业画布结果预览窗点「保存到素材库」，或在本页点「导入」添加本机图片。\n绑定项目文件夹后，项目中已登记的素材也会在这里出现。",
                      actionTitle: "导入", action: openPanel)
        } else if kind == .all, origin == .all, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabsEmpty(symbol: "photo", title: "此范围没有素材", detail: "切换范围查看其他素材。")
        } else {
            LabsEmpty(symbol: "magnifyingglass", title: "没有匹配的素材", detail: "试试其他筛选条件或关键词。",
                      actionTitle: "清除") { query = ""; kind = .all; origin = .all }
        }
    }

    private func inspector(_ selected: [AssetLibraryEntry]) -> some View {
        let writable = selected.filter { AssetLibraryAccess.canWrite($0.owner.destination, in: library) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LabsSectionHeader(selected.count == 1 ? "素材详情" : "已选 \(selected.count) 项") {
                    Button { selection = .init() } label: { Image(systemName: "xmark").font(Labs.caption) }
                        .buttonStyle(LabsButtonStyle(kind: .icon)).accessibilityLabel("关闭详情")
                }
                if selected.count == 1, let entry = selected.first {
                    AssetLibraryInspector(entry: entry, revision: library.assetRevision, editable: !writable.isEmpty && scope != .trash,
                                          referenceProject: referenceProject(entry), openProject: { model.route = .project($0) }) { name, tags in
                        perform {
                            try await AssetLibraryAccess.change(entry, .metadata(name: name, tags: tags), in: library)
                            model.show("已保存修改")
                        }
                    }.id(entry.id)
                } else {
                    ForEach(selected) { entry in
                        Text("\(entry.title) · \(entry.owner.name)").font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
                    }
                    if !writable.isEmpty, writable.count != selected.count {
                        LabsHint(text: "已跳过 \(selected.count - writable.count) 项只读素材，不能对它们执行管理操作。")
                    }
                }
                Divider()
                if scope == .trash {
                    if !writable.isEmpty {
                        LabsButton(title: "恢复", symbol: "arrow.uturn.backward", fullWidth: true) {
                            perform { await changeMany(writable, .restore, label: "已恢复") }
                        }
                    }
                } else {
                    LabsButton(title: "访达", symbol: "folder", fullWidth: true) { reveal(selected) }.help("在访达中显示")
                    let copyTargets = destinations.filter { target in
                        if case .project = target.id { return writable.contains { $0.owner.destination != target.id } }
                        return false
                    }
                    if !copyTargets.isEmpty {
                        Menu("复制到项目…") {
                            ForEach(copyTargets) { target in Button(target.name) { copy(writable, to: target.id) } }
                        }.font(Labs.bodyMedium)
                    }
                    if writable.contains(where: { $0.owner.destination != .library }) {
                        LabsButton(title: "复制", symbol: "tray.and.arrow.down", fullWidth: true) { copy(writable, to: .library) }.help("复制到公共素材库")
                    }
                    if !writable.isEmpty {
                        LabsButton(title: "删除", symbol: "trash", fullWidth: true) { confirmTrash(writable) }.help("移到废纸篓，清空前可以恢复")
                    }
                }
            }.padding(16).disabled(busy)
        }.frame(width: Labs.assetLibraryInspectorWidth)
            .frame(maxHeight: .infinity).background(Labs.sidebar)
    }

    private func referenceProject(_ entry: AssetLibraryEntry) -> ProjectLibrary.Item? {
        guard case let .reference(id?, _, _) = entry.record.origin else { return nil }
        return library.items.first { $0.id == id }
    }

    private var destinations: [AssetLibraryTarget] {
        [.init(id: .library, name: AssetLibraryAccess.publicName)] + library.items.compactMap { item in
            item.status == .available ? .init(id: .project(item.id), name: item.name) : nil
        }
    }

    private func destinationName(_ destination: AssetDestination) -> String {
        switch destination {
        case .library: return AssetLibraryAccess.publicName
        case let .project(id): return library.items.first { $0.id == id }?.name ?? "项目"
        }
    }

    private func openPanel() {
        guard canImport, !busy, sheet == nil else { return }
        let target = AssetLibraryAccess.importDestination(for: scope, in: library)
        let panel = NSOpenPanel()
        panel.title = "导入素材"
        panel.prompt = "选择图片"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .webP, .gif]
        panel.begin { response in
            if response == .OK { sheet = .importFiles(panel.urls, target) }
        }
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard canImport, !busy, sheet == nil, !providers.isEmpty else { return false }
        let target = AssetLibraryAccess.importDestination(for: scope, in: library)
        let files = AssetLibraryDroppedFiles(providers)
        perform {
            let report = await files.importFiles(to: target, in: library)
            present(report.summary, report.failures)
        }
        return true
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() }
            catch { present("操作未完成", [error.localizedDescription]) }
        }
    }

    private func present(_ title: String, _ details: [String]) { sheet = .report(title, details) }

    private func reveal(_ selected: [AssetLibraryEntry]) {
        perform {
            let (urls, failures) = await Task.detached(priority: .userInitiated) {
                var urls: [URL] = [], failures: [String] = []
                for entry in selected {
                    do { urls.append(try entry.fileURL()) }
                    catch { failures.append("\(entry.title)：\(error.localizedDescription)") }
                }
                return (urls, failures)
            }.value
            if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            if !failures.isEmpty { present("部分素材无法在访达中显示", failures) }
        }
    }

    private func copy(_ selected: [AssetLibraryEntry], to destination: AssetDestination) {
        perform {
            var added = 0, duplicates = 0, failures: [String] = []
            for entry in selected where entry.owner.destination != destination {
                do {
                    if try await AssetLibraryAccess.copy(entry, to: destination, in: library).alreadyExisted { duplicates += 1 }
                    else { added += 1 }
                } catch { failures.append("\(entry.title)：\(error.localizedDescription)") }
            }
            present("已复制 \(added) 个，\(duplicates) 个已存在，\(failures.count) 个失败", failures)
        }
    }

    private func confirmTrash(_ entries: [AssetLibraryEntry]) {
        perform {
            let references = try await Task.detached(priority: .userInitiated) {
                try entries.compactMap { entry -> String? in
                    let names = try entry.workflows()
                    return names.isEmpty ? nil : "\(entry.title)（\(entry.owner.name)）：\(names.joined(separator: "、"))"
                }
            }.value
            let detail = references.isEmpty ? "" : "\n\n以下工作流正在引用这些素材，移除后引用会失效：\n" + references.joined(separator: "\n")
            confirmation = .init(title: "移到废纸篓？", actionTitle: "删除",
                                 message: "将 \(entries.count) 项素材移到废纸篓。清空前可以恢复。" + detail) {
                perform { await changeMany(entries, .trash, label: "已移到废纸篓") }
            }
        }
    }

    private func changeMany(_ entries: [AssetLibraryEntry], _ change: AssetLibraryAccess.Change, label: String) async {
        var count = 0, failures: [String] = []
        for entry in entries {
            do { try await AssetLibraryAccess.change(entry, change, in: library); count += 1 }
            catch { failures.append("\(entry.title)：\(error.localizedDescription)") }
        }
        let message = "\(label) \(count) 项"
        if failures.isEmpty { model.show(message) }
        else { present("\(message)，\(failures.count) 项失败", failures) }
    }

    private func confirmPurge() {
        let cutoff = purgeCutoff
        var owners: [AssetDestination: AssetLibraryCollection] = [:]
        for entry in snapshot?.entries ?? [] where entry.record.trashedAt.map({ $0 < cutoff }) == true {
            if AssetLibraryAccess.canWrite(entry.owner.destination, in: library) { owners[entry.owner.destination] = entry.owner }
        }
        confirmation = .init(title: "清空 30 天前的素材？", actionTitle: "永久删除",
                             message: "将永久删除公共素材库及可写项目中超过 30 天的废纸篓素材，不受筛选条件影响，且不可恢复。") {
            perform {
                var count = 0, failures: [String] = []
                for owner in owners.values {
                    do { count += try await AssetLibraryAccess.purge(owner, before: cutoff, in: library) }
                    catch { failures.append("\(owner.name)：\(error.localizedDescription)") }
                }
                present("已永久删除 \(count) 项", failures)
            }
        }
    }
}

private struct AssetLibraryTarget: Identifiable {
    let id: AssetDestination
    let name: String
}

private struct AssetLibraryImportSheet: View {
    let count: Int
    @State var target: AssetDestination
    let options: [AssetLibraryTarget]
    let submit: (AssetDestination) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader("导入素材", subtitle: "已选择 \(count) 个文件")
            Picker("存入", selection: $target) {
                ForEach(options) { Text($0.name).tag($0.id) }
            }.pickerStyle(.menu).font(Labs.body)
            HStack {
                Spacer()
                LabsButton(title: "取消", action: cancel)
                LabsButton(title: "导入", kind: .primary) { submit(target) }
                    .disabled(!options.contains { $0.id == target })
            }
        }.padding(Labs.pagePadding).frame(width: Labs.cardWidth + Labs.searchWidth).background(Labs.paper)
    }
}

private struct AssetLibraryMessage: View {
    let title: String
    let details: [String]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader(title)
            if !details.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                            Text(detail).font(Labs.caption).foregroundStyle(Labs.muted).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxHeight: Labs.assetLibraryPreviewHeight)
            }
            HStack { Spacer(); LabsButton(title: "完成", kind: .primary, action: close) }
        }.padding(Labs.pagePadding).frame(width: Labs.cardWidth + Labs.searchWidth).background(Labs.paper)
    }
}
