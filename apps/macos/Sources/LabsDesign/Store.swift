import Foundation
import SwiftUI

// MARK: - 数据模型（兼容 workspace.json）

struct Project: Identifiable, Hashable {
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

    init() { load() }

    /// 只在内存中构造，不读取数据目录（测试与离屏快照用，集成补充 2026-12-08）。
    init(projects: [Project], sourceLabel: String = "示例数据", isSample: Bool = true) {
        self.projects = projects
        self.sourceLabel = sourceLabel
        self.isSample = isSample
    }

    private var candidates: [URL] {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return [
            support.appendingPathComponent("Labs Design Browser/workspace.json"),
            support.appendingPathComponent("Labs Design/workspace.json")
        ]
    }

    func load() {
        for url in candidates {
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
                projects = parsed.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
                sourceLabel = url.deletingLastPathComponent().lastPathComponent
                isSample = false
                return
            }
        }
        projects = Self.samples
        sourceLabel = "示例数据"
        isSample = true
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

    func insert(_ project: Project) {
        projects.insert(project, at: 0)
        isSample = projects.contains { $0.isSample }
    }
}

// MARK: - 应用状态

enum Route: Hashable {
    case projects, project(String), documents, assets, styles, inspiration, elements, calendar, tasks, account, styleguide
    case canvas, apps, website
}

final class AppModel: ObservableObject {
    @Published var route: Route = .projects
    @Published var showNewProject = false
    @Published var toast: String?
    @Published var search = ""
    @Published var styleGuideTab = "控件"
    @Published var canvasRequest: CanvasOpenRequest?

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
