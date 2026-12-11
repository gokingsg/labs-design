import Foundation
import SwiftUI
import Combine
import LabsProjectStore

// MARK: - 数据模型（兼容 workspace.json）

enum ProjectFolderStatus: String, Codable {
    case available = "可用"
    case readOnly = "只读"
    case missing = "找不到项目文件夹"
    case unbound = "未绑定文件夹"
}

struct Project: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var brief: String
    var style: String
    var updatedAt: Date?
    var sectionCount: Int
    var websiteVersion: Int
    var nodeCount: Int
    var edgeCount: Int
    var isSample: Bool
    var folder: URL? = nil
    var folderStatus: ProjectFolderStatus? = nil
    var createdAt: Date? = nil

    var status: ProjectFolderStatus { folderStatus ?? .unbound }
}

struct GraphCounts {
    var nodes = 0
    var edges = 0
}

// MARK: - 工作区存储（只读加载真实数据，失败时回退示例并标注）

final class WorkspaceStore: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published private(set) var sourceLabel: String = "示例数据"
    @Published private(set) var isSample = true

    /// 旧版原生和网页项目只读保留，供 A7 迁移。
    private let localFile: URL?
    private let webFiles: [URL]
    private let seed: [Project]?
    private let seedLabel: String
    private let fallback: [Project]
    private var legacy: [Project] = []
    private var legacyLabel = "本机项目"
    private var observation: AnyCancellable?
    private var loadTask: Task<Void, Never>?
    private(set) var library: ProjectLibrary?

    @MainActor init() {
        localFile = CanvasDataDirectory.live?.appendingPathComponent("projects.json")
        if localFile != nil, let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            webFiles = ["Labs Design Browser", "Labs Design"].map { support.appendingPathComponent("\($0)/workspace.json") }
        } else { webFiles = [] }
        seed = nil
        seedLabel = "本机项目"
        fallback = Self.samples
        load()
    }

    /// 注入列表与可选的旧版测试文件，不访问默认数据目录。
    init(projects: [Project], sourceLabel: String = "示例数据", isSample: Bool = true, localFile: URL? = nil, webFiles: [URL] = []) {
        self.localFile = localFile
        self.webFiles = webFiles
        seedLabel = sourceLabel
        let seed = isSample ? projects.filter { !$0.isSample } : projects
        self.seed = seed
        fallback = isSample ? projects.filter(\.isSample) : []
        let (legacy, label) = Self.readLegacy(localFile: localFile, webFiles: webFiles, seed: seed, seedLabel: sourceLabel)
        self.legacy = legacy
        legacyLabel = label
        merge([])
    }

    @MainActor func attach(_ library: ProjectLibrary) {
        guard self.library !== library else { return }
        self.library = library
        // @Published 在赋值前发出新值；合并用事件的 items，而非回读属性。
        observation = library.$items.sink { [weak self] items in self?.merge(items) }
    }

    @MainActor func load() {
        loadTask?.cancel()
        library?.reload()
        let localFile = self.localFile, webFiles = self.webFiles, seed = self.seed, seedLabel = self.seedLabel
        loadTask = Task { [weak self] in
            let (legacy, label) = await Task.detached(priority: .utility) {
                Self.readLegacy(localFile: localFile, webFiles: webFiles, seed: seed, seedLabel: seedLabel)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.legacy = legacy
            self.legacyLabel = label
            self.merge(self.library?.items ?? [])
        }
    }

    private func merge(_ items: [ProjectLibrary.Item]) {
        var seen = Set<String>()
        let old = Dictionary(legacy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var merged = items.map { item in
            let previous = old[item.id]
            let manifest = item.manifest
            let status: ProjectFolderStatus
            switch item.status {
            case .available: status = .available
            case .readOnly: status = .readOnly
            case .missing: status = .missing
            }
            return Project(id: item.id, name: manifest?.name ?? item.name, brief: manifest?.brief ?? previous?.brief ?? "",
                           style: manifest?.style ?? previous?.style ?? "editorial", updatedAt: manifest?.updatedAt ?? previous?.updatedAt,
                           sectionCount: previous?.sectionCount ?? 0, websiteVersion: previous?.websiteVersion ?? 0,
                           nodeCount: previous?.nodeCount ?? 0, edgeCount: previous?.edgeCount ?? 0, isSample: previous?.isSample ?? false,
                           folder: item.root, folderStatus: status, createdAt: manifest?.createdAt)
        } + legacy
        if merged.isEmpty { merged = fallback }
        projects = merged.filter { seen.insert($0.id).inserted }
        isSample = items.isEmpty && legacy.isEmpty && !projects.isEmpty
        sourceLabel = !items.isEmpty ? (legacy.isEmpty ? "项目文件夹" : "项目文件夹与旧工作区") : legacy.isEmpty ? "示例数据" : legacyLabel
    }

    private static func readLegacy(localFile: URL?, webFiles: [URL], seed: [Project]?, seedLabel: String) -> ([Project], String) {
        let local = localFile.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder.labsProjects.decode([Project].self, from: $0) } ?? []
        var web = seed ?? []
        var label = seedLabel
        for url in webFiles {
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawProjects = root["projects"] as? [[String: Any]] else { continue }
            let graphs = root["graphs"] as? [String: [String: Any]] ?? [:]
            var parsed: [Project] = []
            for raw in rawProjects {
                guard let id = raw["id"] as? String, let name = raw["name"] as? String else { continue }
                let counts = Self.counts(for: id, graphs: graphs)
                parsed.append(Project(
                    id: id,
                    name: name,
                    brief: raw["brief"] as? String ?? "",
                    style: raw["style"] as? String ?? "editorial",
                    updatedAt: Self.date(raw["updatedAt"] as? String),
                    sectionCount: (raw["sections"] as? [Any])?.count ?? 0,
                    websiteVersion: raw["websiteVersion"] as? Int ?? 0,
                    nodeCount: counts.nodes,
                    edgeCount: counts.edges,
                    isSample: raw["mock"] as? Bool ?? false
                ))
            }
            if !parsed.isEmpty {
                web = parsed + web
                label = url.deletingLastPathComponent().lastPathComponent
                break
            }
        }
        var ids = Set<String>()
        let projects = (local + web).filter { ids.insert($0.id).inserted }.map { project in
            var value = project
            value.folder = nil
            value.folderStatus = .unbound
            return value
        }.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        return (projects, local.isEmpty ? label : web.isEmpty ? "本机项目" : "旧工作区")
    }

    private static func counts(for id: String, graphs: [String: [String: Any]]) -> GraphCounts {
        var result = GraphCounts()
        guard let docs = graphs[id] else { return result }
        for (_, doc) in docs {
            guard let graph = doc as? [String: Any] else { continue }
            result.nodes += (graph["nodes"] as? [Any])?.count ?? 0
            result.edges += (graph["edges"] as? [Any])?.count ?? 0
        }
        return result
    }

    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let value = formatter.date(from: text) { return value }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    private static let samples: [Project] = [
        Project(id: "sample-1", name: "品牌开放日", brief: "主视觉与活动物料,编辑风格,克制留白。", style: "editorial",
                updatedAt: Date().addingTimeInterval(-3600 * 5), sectionCount: 6, websiteVersion: 3,
                nodeCount: 9, edgeCount: 8, isSample: true),
        Project(id: "sample-2", name: "GPU 集群落地页", brief: "深色科技感,单强调色,双宽交付。", style: "dark",
                updatedAt: Date().addingTimeInterval(-3600 * 30), sectionCount: 8, websiteVersion: 1,
                nodeCount: 6, edgeCount: 5, isSample: true),
        Project(id: "sample-3", name: "周会排期看板", brief: "周历与任务记录,团队协作。", style: "system",
                updatedAt: Date().addingTimeInterval(-3600 * 80), sectionCount: 3, websiteVersion: 0,
                nodeCount: 4, edgeCount: 3, isSample: true)
    ]

}

// MARK: - 应用状态

enum Route: Hashable {
    case projects, project(String), documents, assets, styles, inspiration, elements, calendar, tasks, account, styleguide
    case canvas, apps, website, capture
}

final class AppModel: ObservableObject {
    @Published var route: Route = .projects
    @Published var showNewProject = false
    @Published var toast: String?
    @Published var search = ""
    @Published var styleGuideTab = "控件"
    @Published var canvasRequest: CanvasOpenRequest?
    /// 资产 › 素材的筛选范围（docs/20）：nil 为全部；项目页「在资产中查看」设为该项目。
    @Published var assetScope: AssetDestination?

    func openCanvas(_ target: CanvasOpenRequest.Target) {
        canvasRequest = CanvasOpenRequest(target: target)
        route = .canvas
    }

    func show(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.toast == text { self?.toast = nil }
        }
    }
}

private extension JSONDecoder {
    static var labsProjects: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
