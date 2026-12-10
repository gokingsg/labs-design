import LabsProjectStore
import SwiftUI

extension LegacyMigrationSource {
    static var projectPagesLive: Self? {
        guard NSClassFromString("XCTestCase") == nil,
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return Self(dataRoot: support.appendingPathComponent("Labs Design", isDirectory: true),
                    webRoots: ["Labs Design Browser", "Labs Design"].map { support.appendingPathComponent($0, isDirectory: true) })
    }
}

private enum LegacyMigrationSourceKey: EnvironmentKey {
    static var defaultValue: LegacyMigrationSource? { .projectPagesLive }
}

extension EnvironmentValues {
    var legacyMigrationSource: LegacyMigrationSource? {
        get { self[LegacyMigrationSourceKey.self] }
        set { self[LegacyMigrationSourceKey.self] = newValue }
    }
}

extension LegacyMigrationReport {
    var hasData: Bool { workflowCopied || runsImported > 0 || assetsImported > 0 }
    var counts: String { "画布 \(workflowCopied ? 1 : 0) 份、运行 \(runsImported) 次、产出 \(outputFiles) 个文件、素材 \(assetsImported) 个" }
    var importedMessage: String { hasData ? "已迁入：\(counts)" : "没有新增旧版数据。" }
}

@MainActor
final class LegacyMigrationModel: ObservableObject {
    enum Notice {
        case progress(String)
        case finished(String, details: [String])

        var text: String {
            switch self { case .progress(let text), .finished(let text, _): text }
        }
        var details: [String] {
            if case .finished(_, let details) = self { return details }
            return []
        }
        var busy: Bool {
            if case .progress = self { return true }
            return false
        }
    }

    @Published private(set) var notice: Notice?
    var busy: Bool { notice?.busy == true }

    func clear() { if !busy { notice = nil } }

    /// 沿用 A6 的绑定；只有完成绑定才开始迁入，迁入出错不撤销索引。
    func bind(_ project: Project, at target: URL, library: ProjectLibrary, source: LegacyMigrationSource?) async throws -> ProjectManifest {
        if let source {
            try await Task.detached(priority: .utility) { try LegacyMigration.validateDestination(target, from: source) }.value
        }
        guard !library.items.contains(where: { $0.id == project.id }) else {
            throw ProjectStoreError(.notEmpty, "这个项目已绑定文件夹。")
        }
        let folder = try library.create(name: project.name, brief: project.brief, style: project.style, at: target, id: project.id)
        if let source { await migrate(folder, library: library, source: source) }
        return folder.manifest
    }

    func migrate(_ folder: ProjectFolder, library: ProjectLibrary, source: LegacyMigrationSource) async {
        guard !busy else { return }
        notice = .progress("正在迁入旧版数据…")
        do {
            let report = try await copy(folder, from: source)
            library.assetsChanged() // 去重命中也可能恢复废纸篓中的素材。
            notice = .finished(report.importedMessage, details: report.skipped)
        } catch {
            library.assetsChanged() // 迁入可能已部分落盘。
            notice = .finished("迁入未完成。项目仍已绑定，可在项目详情重试。\n\(error.localizedDescription)", details: [])
        }
    }

    func migrateAll(_ projects: [Project], under parent: URL, library: ProjectLibrary, source: LegacyMigrationSource) async {
        guard !busy, !projects.isEmpty else { return }
        var success = 0, failure = 0, details: [String] = []
        for (index, project) in projects.enumerated() {
            notice = .progress("正在迁入 \(index + 1)/\(projects.count)：\(project.name)")
            var bindingCompleted = false
            do {
                let target = try await Task.detached(priority: .utility) {
                    let target = parent.appendingPathComponent(try SafeName.unique(project.name, ext: "", in: parent), isDirectory: true)
                    try LegacyMigration.validateDestination(target, from: source)
                    return target
                }.value
                guard !library.items.contains(where: { $0.id == project.id }) else {
                    throw ProjectStoreError(.notEmpty, "这个项目已绑定文件夹。")
                }
                let folder = try library.create(name: project.name, brief: project.brief, style: project.style, at: target, id: project.id)
                bindingCompleted = true
                let report = try await copy(folder, from: source)
                library.assetsChanged()
                success += 1
                details.append("「\(project.name)」：\(report.importedMessage)")
                details.append(contentsOf: report.skipped.map { "「\(project.name)」：\($0)" })
            } catch {
                failure += 1
                if bindingCompleted { library.assetsChanged() }
                let next = bindingCompleted ? "项目仍已绑定，可在项目详情重试。" : "未绑定文件夹。"
                details.append("「\(project.name)」：\(error.localizedDescription) \(next)")
            }
        }
        notice = .finished("全部迁入完成：成功 \(success) 个，失败 \(failure) 个。", details: details)
    }

    private func copy(_ folder: ProjectFolder, from source: LegacyMigrationSource) async throws -> LegacyMigrationReport {
        try await Task.detached(priority: .utility) {
            try LegacyMigration.migrate(projectID: folder.manifest.id, from: source, into: folder)
        }.value
    }
}

struct LegacyMigrationBanner: View {
    let notice: LegacyMigrationModel.Notice
    var dismiss: (() -> Void)? = nil
    @State private var expanded = false

    var body: some View {
        LabsPanel {
            HStack(alignment: .top, spacing: Labs.radiusM) {
                if notice.busy { ProgressView().controlSize(.small) }
                Text(notice.text).font(Labs.bodyMedium).foregroundStyle(Labs.ink).textSelection(.enabled)
                Spacer(minLength: 0)
                if !notice.busy, let dismiss {
                    LabsButton(title: "", symbol: "xmark", kind: .icon, action: dismiss).accessibilityLabel("关闭迁入提示")
                }
            }
            if !notice.details.isEmpty {
                DisclosureGroup("查看迁入详情（\(notice.details.count) 项）", isExpanded: $expanded) { reasons }
                    .font(Labs.caption).foregroundStyle(Labs.muted).padding(.top, Labs.radiusS)
            }
        }
    }

    private var reasons: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            ForEach(Array(notice.details.enumerated()), id: \.offset) { _, reason in
                Text(reason).font(Labs.caption).foregroundStyle(Labs.muted).textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, Labs.radiusS)
    }
}

struct LegacyProjectMigrationRow: View {
    let project: Project
    let source: LegacyMigrationSource
    @EnvironmentObject private var library: ProjectLibrary
    @StateObject private var migration = LegacyMigrationModel()
    @State private var inspection: Inspection?
    @State private var error: String?

    private struct Inspection: Sendable {
        let inventory: LegacyMigrationReport
        let lastMigration: Date?
        let receiptError: String?
    }

    var body: some View {
        // 容器始终存在；首次扫描时尚无结果，不能把 task 挂在空 Group 上。
        VStack(alignment: .leading, spacing: 0) {
            if let inspection, inspection.inventory.hasData || !inspection.inventory.skipped.isEmpty
                || inspection.lastMigration != nil || inspection.receiptError != nil {
                summary(inspection.inventory, last: inspection.lastMigration, receiptError: inspection.receiptError)
            }
            if let notice = migration.notice { LegacyMigrationBanner(notice: notice, dismiss: migration.clear).padding(.top, Labs.radiusM) }
            if let error { LabsHint(text: error).padding(.top, Labs.radiusM) }
        }.task(id: project.folder) { await inspect() }
    }

    func summary(_ inventory: LegacyMigrationReport, last: Date?, receiptError: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            Divider().overlay(Labs.hairline)
            HStack(alignment: .top, spacing: Labs.gridGap) {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text(inventory.hasData ? "旧版数据：可迁入 \(inventory.counts)" : "旧版数据：未找到可迁入的文件")
                        .font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    if let last {
                        Text("上次迁入：\(ProjectDates.full(last))").font(Labs.caption).foregroundStyle(Labs.muted)
                    }
                    if let receiptError { LabsHint(text: receiptError) }
                    if !inventory.skipped.isEmpty {
                        DisclosureGroup("查看扫描时跳过的项目（\(inventory.skipped.count) 项）") {
                            ForEach(Array(inventory.skipped.enumerated()), id: \.offset) { _, reason in
                                Text(reason).textSelection(.enabled)
                            }
                        }.font(Labs.caption).foregroundStyle(Labs.muted)
                    }
                }
                Spacer(minLength: 0)
                if project.status == .available, inventory.hasData || !inventory.skipped.isEmpty {
                    LabsButton(title: "迁入", symbol: "square.and.arrow.down") { Task { await retry() } }.help("迁入旧版数据")
                        .disabled(migration.busy)
                }
            }
        }.padding(.top, Labs.radiusL)
    }

    private func inspect() async {
        do {
            let folder = try library.folder(project.id)
            let source = self.source, id = project.id
            let loaded = try await Task.detached(priority: .utility) { () throws -> Inspection in
                let inventory = try LegacyMigration.inventory(projectID: id, from: source)
                do { return Inspection(inventory: inventory, lastMigration: try LegacyMigration.lastMigration(in: folder), receiptError: nil) }
                catch { return Inspection(inventory: inventory, lastMigration: nil, receiptError: "无法读取上次迁入记录：\(error.localizedDescription)") }
            }.value
            guard !Task.isCancelled else { return }
            inspection = loaded
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func retry() async {
        do {
            let folder = try library.folder(project.id)
            await migration.migrate(folder, library: library, source: source)
            await inspect()
        } catch { self.error = error.localizedDescription }
    }
}
