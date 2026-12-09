import AppKit
import ImageIO
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import UniformTypeIdentifiers

struct CanvasBodyHistoryEntry: Identifiable, Sendable {
    let id: String
    let item: JSONValue?
    let mock: Bool?
    let problems: [String]

    var kind: String { item?["kind"]?.stringValue ?? "m1" }
    var definition: String? { Self.definitions[kind] }
    var at: String { item?["at"]?.stringValue ?? "" }
    var candidates: [JSONValue] { item?["candidates"]?.arrayValue ?? [] }
    var summary: String { item?["title"]?.stringValue ?? item?["brief"]?.stringValue ?? id }
    var countLabel: String { kind == "deck" ? "\(item?["pages"]?.arrayValue?.count ?? 0) 页" : "\(candidates.count) 个候选" }
    var canRestore: Bool { item != nil && definition != nil && !candidates.isEmpty && problems.isEmpty }
    var moduleLabel: String {
        guard item != nil else { return "损坏或缺失的存档" }
        switch kind {
        case "slideStyle": return item?["mode"] == "auto" ? "风格自拟" : "样式探索"
        case "deck": return "演示文稿"
        default: return definition.flatMap { NodeCatalog.standard.definition($0)?.title } ?? "其他模块"
        }
    }
    var sourceLabel: String { mock.map { $0 ? "模拟" : "非模拟" } ?? "来源未标注" }

    static let definitions = ["m1": "M1", "m2": "M2", "fusion": "image.fusion", "separation": "image.separate", "vectorize": "image.vectorize"]
}

enum CanvasBodyHistoryArchive {
    struct Listing: Sendable {
        let entries: [CanvasBodyHistoryEntry]
        var problem: String? = nil
    }

    static func read(_ history: URL, knownMock: [String: Bool]) -> Listing {
        let directories: [URL]
        do { directories = try FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Listing(entries: knownMock.map { id, mock in missing(id, mock: mock, problem: "存档目录不存在。") }.sorted { $0.id > $1.id })
        } catch { return Listing(entries: [], problem: "无法读取运行历史目录：\(error.localizedDescription)") }
        var entries = directories.compactMap { url -> CanvasBodyHistoryEntry? in
            let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info?.isDirectory == true || info?.isSymbolicLink == true else { return nil }
            return read(id: url.lastPathComponent, history: history, knownMock: knownMock[url.lastPathComponent])
        }
        let found = Set(entries.map(\.id))
        for (id, mock) in knownMock where !found.contains(id) {
            entries.append(missing(id, mock: mock, problem: "存档目录不存在。"))
        }
        return Listing(entries: entries.sorted { ($0.at, $0.id) > ($1.at, $1.id) })
    }

    static func read(id: String, history: URL, knownMock: Bool?) -> CanvasBodyHistoryEntry {
        guard CanvasBodyArchiveFile.file("meta.json", id: id, history: history) != nil else {
            return missing(id, mock: knownMock, problem: "元数据文件缺失或路径不安全。")
        }
        guard let meta = HistoryArchive.readMeta(historyId: id, in: history), meta["id"]?.stringValue == id,
              let at = meta["at"]?.stringValue, !at.isEmpty else {
            return missing(id, mock: knownMock, problem: "元数据格式损坏，无法读取。")
        }
        let kind = meta["kind"]?.stringValue ?? "m1"
        let item = CanvasBodyHistoryEntry.definitions[kind] == nil ? meta : HistoryArchive.itemToJSON(meta, historyRoot: history)
        var issues: [String] = []
        var checked = Set<String>()
        func check(_ name: String?) {
            guard let name else { issues.append("存档缺少文件名。"); return }
            if checked.insert(name).inserted, CanvasBodyArchiveFile.file(name, id: id, history: history) == nil {
                issues.append("存档文件缺失或路径不安全：\(name)")
            }
        }
        func checkRef(_ reference: String?) {
            guard let parts = CanvasBodyArchiveFile.parts(reference), parts.id == id else {
                issues.append("存档中的文件引用无效。"); return
            }
            check(parts.name)
        }
        for ref in meta["refs"]?.arrayValue ?? [] { check(ref["file"]?.stringValue) }
        switch kind {
        case "slideStyle":
            if meta["candidates"]?.arrayValue?.isEmpty != false { issues.append("样式方案列表缺失。") }
            for candidate in meta["candidates"]?.arrayValue ?? [] where candidate["ok"] == true {
                let pages = candidate["pages"]?.arrayValue ?? []
                if pages.isEmpty { issues.append("样式方案缺少关键页。") }
                for page in pages { check(page["file"]?.stringValue) }
                if let design = candidate["designMdUrl"]?.stringValue { checkRef(design) }
                for asset in candidate["assets"]?.arrayValue ?? [] { check(asset["file"]?.stringValue) }
            }
        case "deck":
            check("deck.html"); check("plan.json")
            let pages = meta["pages"]?.arrayValue ?? []
            if pages.isEmpty { issues.append("文稿页列表缺失。") }
            for page in pages {
                check(page["file"]?.stringValue)
                if let draft = page["draftUrl"]?.stringValue { checkRef(draft) }
            }
        default:
            if CanvasBodyHistoryEntry.definitions[kind] != nil, meta["candidates"]?.arrayValue?.isEmpty != false {
                issues.append("没有可用的候选列表。")
            }
            for candidate in meta["candidates"]?.arrayValue ?? [] {
                check(candidate["file"]?.stringValue)
                for key in ["svgUrl", "reportUrl"] { if let ref = candidate[key]?.stringValue { checkRef(ref) } }
            }
        }
        let isMock = knownMock == true ? true : (meta["mock"]?.boolValue ?? knownMock)
        return .init(id: id, item: item, mock: isMock, problems: issues)
    }

    private static func missing(_ id: String, mock: Bool?, problem: String) -> CanvasBodyHistoryEntry {
        .init(id: id, item: nil, mock: mock, problems: [problem])
    }

    @MainActor static func mockIndex(_ jobs: [CanvasJob]) -> [String: Bool] {
        var known: [String: Bool] = [:]
        for job in jobs {
            let refs = job.outputs.values.map { output in
                (output.value, CanvasArchiveReference.collect(from: ["node": output]).ids)
            }
            for id in job.historyIds where known[id] == nil {
                known[id] = refs.first { $0.1.contains(id) }?.0.mock ?? job.mock
            }
        }
        return known
    }
}

struct CanvasBodyHistoryDialog: View {
    @ObservedObject var model: CanvasPageModel
    var initialListing: CanvasBodyHistoryArchive.Listing? = nil
    @State private var listing: CanvasBodyHistoryArchive.Listing?
    @State private var preview: CanvasBodyLightbox.Selection?
    @State private var restoring = false
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let history = model.runs.environment.historyDirectory
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack {
                Text("运行历史").font(Labs.title)
                Spacer()
                LabsButton(title: "关闭", symbol: "xmark", kind: .quiet) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("查看本机存档。恢复图像运行会插入新节点，保留现有画布，不重新生成。")
                .font(Labs.caption).foregroundStyle(Labs.muted)
            if let notice { Text(notice).font(Labs.caption).textSelection(.enabled) }
            // 弹窗在打开那一刻按内容定高；存档是异步读取的，读取中只有一行，读完后弹窗不会再长高，
            // 结果只露出第一条（用户实测 2026-12-09）。内容区在各状态下都占同一固定高度。
            Group {
                if let listing = listing ?? initialListing {
                    if let problem = listing.problem {
                        Text(problem).font(Labs.body).foregroundStyle(Labs.error)
                    } else if listing.entries.isEmpty {
                        Text("还没有运行存档。生成结果后可回到这里查看。").font(Labs.body).foregroundStyle(Labs.muted)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: Labs.radiusM) {
                                ForEach(listing.entries) { entry in row(entry, history: history) }
                            }
                        }
                    }
                } else { ProgressView("正在读取运行历史…").controlSize(.small) }
            }.frame(maxWidth: .infinity, minHeight: Self.listHeight, maxHeight: Self.listHeight, alignment: .topLeading)
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth).foregroundStyle(Labs.ink).background(Labs.paper)
            .task(id: history) {
                guard initialListing == nil else { return }
                let mock = CanvasBodyHistoryArchive.mockIndex(model.sessions.jobs.records)
                let loaded = await Task.detached(priority: .utility) { CanvasBodyHistoryArchive.read(history, knownMock: mock) }.value
                if !Task.isCancelled { listing = loaded }
            }
            .sheet(item: $preview) { CanvasBodyLightbox(selection: $0, history: history) }
    }

    static let listHeight = Labs.settingsHeight - Labs.toolbarHeight

    private func row(_ entry: CanvasBodyHistoryEntry, history: URL) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            HStack {
                Text(entry.moduleLabel).font(Labs.bodyMedium)
                Text(Self.time(entry.at)).font(Labs.caption).foregroundStyle(Labs.muted)
                if entry.item != nil { Text(entry.countLabel).font(Labs.caption).foregroundStyle(Labs.muted) }
                LabsBadge(text: entry.sourceLabel, tone: entry.mock == false ? .success : .warning)
                Spacer()
                if entry.definition != nil, entry.item != nil {
                    LabsButton(title: "恢复", symbol: "plus.rectangle.on.rectangle", kind: .quiet) { restore(entry, history: history) }
                        .disabled(!entry.canRestore || model.runs.isRunning || restoring)
                } else if ["slideStyle", "deck"].contains(entry.kind), entry.item != nil {
                    LabsButton(title: "在访达中显示", symbol: "folder", kind: .quiet) {
                        if entry.kind == "deck", let file = CanvasBodyArchiveFile.file("deck.html", id: entry.id, history: history) {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        } else if let dir = CanvasBodyArchiveFile.directory(entry.id, history: history) {
                            NSWorkspace.shared.activateFileViewerSelecting([dir])
                        } else { notice = "存档目录缺失。" }
                    }
                }
            }
            Text(entry.summary).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1).help(entry.summary)
            if ["slideStyle", "deck"].contains(entry.kind) { Text("网页版无恢复").font(Labs.caption).foregroundStyle(Labs.muted) }
            if !entry.problems.isEmpty {
                Text(entry.problems.joined(separator: "\n")).font(Labs.caption).foregroundStyle(Labs.error).textSelection(.enabled)
            }
            if entry.definition != nil, entry.problems.isEmpty { pictures(entry, history: history) }
        }.padding(Labs.radiusM).frame(maxWidth: .infinity, alignment: .leading)
            .background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private func pictures(_ entry: CanvasBodyHistoryEntry, history: URL) -> some View {
        let pictures = CanvasBodyResult(entry.item).candidates
        let exports: [CanvasBodyLightbox.Export?] = entry.candidates.map { candidate in
            candidate["file"]?.stringValue.map { .init(id: entry.id, filename: $0) }
        }
        let context = saveContext(for: entry)
        // 用户反馈（2026-12-09）：导出与保存到素材库只放在预览窗口里；列表只放统一尺寸的缩略图，左对齐排列。
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.thumbWidth, maximum: Self.thumbWidth), spacing: Labs.radiusM, alignment: .topLeading)],
                         alignment: .leading, spacing: Labs.radiusM) {
            ForEach(pictures.indices, id: \.self) { index in
                Button {
                    preview = .init(images: pictures, index: index, label: entry.sourceLabel, plan: CanvasBodyResult(entry.item).text,
                                    exports: exports, assetSaveContext: context)
                } label: {
                    VStack(alignment: .leading, spacing: Labs.radiusXS) {
                        CanvasBodyThumbnail(picture: pictures[index], history: history, height: Self.thumbHeight, width: Self.thumbWidth)
                        Text(pictures[index].title).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
                            .frame(width: Self.thumbWidth, alignment: .leading)
                    }
                }.buttonStyle(LabsPlainPressStyle())
                    .help("预览\(pictures[index].title)；可在预览中导出原图或保存到素材库")
                    .accessibilityLabel("预览\(pictures[index].title)")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    static let thumbHeight = Labs.listRowHeight * 2
    static let thumbWidth = Labs.listRowHeight * 3

    private func saveContext(for entry: CanvasBodyHistoryEntry) -> CanvasAssetSaveContext {
        let job = model.sessions.jobs.records.first { $0.historyIds.contains(entry.id) }
        let nodes = job?.outputs.keys.sorted().filter { node in
            guard let output = job?.outputs[node] else { return false }
            return CanvasArchiveReference.collect(from: [node: output]).images.contains { $0.id == entry.id }
        } ?? []
        // 当索引能定位到生成节点时保留真实来源；早期裸存档没有节点 ID，不猜测。
        let node = job?.currentNode.flatMap { nodes.contains($0) ? $0 : nil } ?? nodes.first ?? (job?.nodes.count == 1 ? job?.nodes.first?.id : nil)
        return CanvasAssetSaveContext(library: model.library, projectID: model.projectID, workflow: model.workflowName,
                                      nodeID: node ?? "", mock: entry.mock == true, sourceProjectID: job?.projectId,
                                      titles: CanvasAssetSaveContext.candidateTitles(entry.item))
    }

    private func restore(_ entry: CanvasBodyHistoryEntry, history: URL) {
        restoring = true; notice = nil
        let session = model.session
        Task {
            defer { restoring = false }
            do {
                let restored = try await Task.detached(priority: .utility) {
                    let fresh = CanvasBodyHistoryArchive.read(id: entry.id, history: history, knownMock: entry.mock)
                    return try CanvasBodyHistoryRestore.prepare(fresh, history: history)
                }.value
                guard model.session === session else { throw CanvasFileError("当前项目已切换。") }
                try CanvasBodyHistoryRestore.insert(restored, model: model)
                dismiss()
            } catch { notice = "恢复失败：\(error.localizedDescription)" }
        }
    }

    private static func time(_ text: String) -> String {
        let parsed = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
        return parsed?.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute().locale(Locale(identifier: "zh_CN"))) ?? text
    }
}

struct CanvasBodyCandidateExport: View {
    let history: URL
    let id: String
    let filename: String
    let report: (String) -> Void

    var body: some View {
        LabsButton(title: "导出原图", symbol: "square.and.arrow.down", kind: .secondary) {
            do { try CanvasBodyExport(history: history, id: id, filename: filename, kind: .image).choose(report: report) }
            catch { report(error.localizedDescription) }
        }
    }
}
