import Foundation
import LabsGraphCore

// docs/20 项目与素材（A0 契约，2026-12-09）。磁盘格式见 docs/04 §10。
// 本文件只放数据结构与统一保存接口；实现（项目文件夹、素材登记、项目索引、保存）由 A1 完成。
// 只依赖 Foundation 与 LabsGraphCore；不得引用 AppKit、SwiftUI、画布或网络。

/// 项目文件夹里的固定位置。中文目录名给用户在访达里看，`.labs/` 放机器信息。
public enum ProjectLayout {
    public static let workflows = "工作流"
    public static let outputs = "产出"
    public static let assets = "素材"
    public static let exports = "导出"
    public static let meta = ".labs"
    public static let projectFile = ".labs/project.json"
    public static let assetsFile = ".labs/assets.json"
    public static let runsFile = ".labs/runs.json"
    public static let history = ".labs/history"
    public static let trash = ".labs/trash"
    public static let lockFile = ".labs/.lock"
    /// 项目文件夹格式版本；读到更高版本时只读打开并提示升级应用。
    public static let formatVersion = 1
}

/// 素材在集合里的存放子目录，由来源决定。
public enum AssetFolder: String, Codable, Sendable, CaseIterable {
    case reference = "素材/参考"    // 上传、抓取、旧工作区迁入
    case picked = "素材/选用"       // 从运行产出或网站产物保存
    case linked = "素材/引用"       // 从其他项目或公共素材库引用来的副本

    public static func `for`(_ origin: AssetOrigin) -> AssetFolder {
        switch origin {
        case .canvasRun, .website: return .picked
        case .reference: return .linked
        case .upload, .capture, .legacyImport: return .reference
        }
    }
}

/// `.labs/project.json`
public struct ProjectManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var id: String              // 小写 UUID；迁入的旧项目沿用原 ID
    public var name: String
    public var brief: String
    public var style: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(formatVersion: Int = ProjectLayout.formatVersion, id: String, name: String, brief: String = "", style: String = "editorial",
                createdAt: Date, updatedAt: Date) {
        self.formatVersion = formatVersion; self.id = id; self.name = name; self.brief = brief; self.style = style
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

public enum AssetKind: String, Codable, Sendable {
    case image          // 本期
    case design         // 预留：网站设计稿 HTML 快照
    case capture        // 预留：网页抓取快照
    case file           // 其他文件
}

/// 素材来源。JSON 形如 `{"type":"canvasRun","projectId":…}`，字段名见 docs/04 §10.3。
public enum AssetOrigin: Equatable, Sendable {
    case canvasRun(projectID: String, workflow: String, runID: String, nodeID: String)
    case upload(filename: String?)
    case capture(url: String)
    /// 预留给网站项目：渲染截图、模块、导出包。
    case website(projectID: String, version: Int, artifact: String)
    /// 从其他项目或公共素材库复制来的副本；`projectID` 为 nil 表示来自公共素材库。
    case reference(projectID: String?, projectName: String?, assetID: String)
    /// 从旧网页工作区等迁入；`legacyID` 用于幂等。
    case legacyImport(source: String, legacyID: String)
}

extension AssetOrigin: Codable {
    private enum Keys: String, CodingKey {
        case type, projectId, workflow, runId, nodeId, filename, url, version, artifact, projectName, assetId, source, legacyId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "canvasRun":
            self = .canvasRun(projectID: try c.decode(String.self, forKey: .projectId), workflow: try c.decode(String.self, forKey: .workflow),
                              runID: try c.decode(String.self, forKey: .runId), nodeID: try c.decode(String.self, forKey: .nodeId))
        case "upload": self = .upload(filename: try c.decodeIfPresent(String.self, forKey: .filename))
        case "capture": self = .capture(url: try c.decode(String.self, forKey: .url))
        case "website":
            self = .website(projectID: try c.decode(String.self, forKey: .projectId), version: try c.decode(Int.self, forKey: .version),
                            artifact: try c.decode(String.self, forKey: .artifact))
        case "reference":
            self = .reference(projectID: try c.decodeIfPresent(String.self, forKey: .projectId),
                              projectName: try c.decodeIfPresent(String.self, forKey: .projectName),
                              assetID: try c.decode(String.self, forKey: .assetId))
        case "legacyImport":
            self = .legacyImport(source: try c.decode(String.self, forKey: .source), legacyID: try c.decode(String.self, forKey: .legacyId))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "未知的素材来源类型：\(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case let .canvasRun(projectID, workflow, runID, nodeID):
            try c.encode("canvasRun", forKey: .type); try c.encode(projectID, forKey: .projectId)
            try c.encode(workflow, forKey: .workflow); try c.encode(runID, forKey: .runId); try c.encode(nodeID, forKey: .nodeId)
        case let .upload(filename):
            try c.encode("upload", forKey: .type); try c.encodeIfPresent(filename, forKey: .filename)
        case let .capture(url):
            try c.encode("capture", forKey: .type); try c.encode(url, forKey: .url)
        case let .website(projectID, version, artifact):
            try c.encode("website", forKey: .type); try c.encode(projectID, forKey: .projectId)
            try c.encode(version, forKey: .version); try c.encode(artifact, forKey: .artifact)
        case let .reference(projectID, projectName, assetID):
            try c.encode("reference", forKey: .type); try c.encodeIfPresent(projectID, forKey: .projectId)
            try c.encodeIfPresent(projectName, forKey: .projectName); try c.encode(assetID, forKey: .assetId)
        case let .legacyImport(source, legacyID):
            try c.encode("legacyImport", forKey: .type); try c.encode(source, forKey: .source); try c.encode(legacyID, forKey: .legacyId)
        }
    }
}

/// `.labs/assets.json` 数组里的一条。
public struct AssetRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String              // "ast_" + 16 位小写十六进制随机数
    public var path: String            // 相对集合根目录，用 "/" 分隔，例如 "素材/选用/围桌团圆.png"
    public var sha256: String          // 小写十六进制
    public var mime: String
    public var kind: AssetKind
    public var name: String            // 显示名，可与文件名不同
    public var bytes: Int
    public var width: Int?
    public var height: Int?
    public var origin: AssetOrigin
    public var mock: Bool              // 模拟结果，界面必须标注
    public var tags: [String]
    public var createdAt: Date
    public var trashedAt: Date?        // 非 nil 表示在废纸篓（文件已移入 .labs/trash/）

    public init(id: String, path: String, sha256: String, mime: String, kind: AssetKind, name: String, bytes: Int,
                width: Int? = nil, height: Int? = nil, origin: AssetOrigin, mock: Bool, tags: [String] = [],
                createdAt: Date, trashedAt: Date? = nil) {
        self.id = id; self.path = path; self.sha256 = sha256; self.mime = mime; self.kind = kind; self.name = name; self.bytes = bytes
        self.width = width; self.height = height; self.origin = origin; self.mock = mock; self.tags = tags
        self.createdAt = createdAt; self.trashedAt = trashedAt
    }
}

/// 要保存的东西。各功能页只负责组装它，保存逻辑统一在 `AssetSaving`。
public struct AssetDraft: Sendable {
    public enum Payload: Sendable {
        case data(Data)
        case file(URL)       // 复制，不移动原文件
    }
    public var payload: Payload
    public var mime: String
    public var suggestedName: String   // 不含扩展名；扩展名由 mime 决定
    public var origin: AssetOrigin
    public var mock: Bool

    public init(payload: Payload, mime: String, suggestedName: String, origin: AssetOrigin, mock: Bool) {
        self.payload = payload; self.mime = mime; self.suggestedName = suggestedName; self.origin = origin; self.mock = mock
    }
}

public enum AssetDestination: Equatable, Hashable, Sendable {
    case project(String)   // 项目 ID
    case library           // 公共素材库
}

public struct AssetSaveResult: Equatable, Sendable {
    public var record: AssetRecord
    public var destination: AssetDestination
    /// 同一集合里已有相同 sha256 的素材：没有重复保存，返回已有记录（若在废纸篓则已恢复）。
    public var alreadyExisted: Bool

    public init(record: AssetRecord, destination: AssetDestination, alreadyExisted: Bool) {
        self.record = record; self.destination = destination; self.alreadyExisted = alreadyExisted
    }
}

/// 统一的「保存到素材库」入口（docs/20 §6.1）。
public protocol AssetSaving: Sendable {
    func save(_ draft: AssetDraft, to destination: AssetDestination) async throws -> AssetSaveResult
}

/// 节点参数里引用素材的写法：`asset:<集合>/<素材ID>`，集合为项目 ID 或 `library`（docs/04 §10.5）。
public struct AssetReference: Equatable, Hashable, Sendable {
    public var destination: AssetDestination
    public var assetID: String

    public init(destination: AssetDestination, assetID: String) { self.destination = destination; self.assetID = assetID }

    public var string: String {
        switch destination {
        case .project(let id): return "asset:\(id)/\(assetID)"
        case .library: return "asset:library/\(assetID)"
        }
    }

    public init?(_ string: String) {
        guard string.hasPrefix("asset:") else { return nil }
        let parts = string.dropFirst("asset:".count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        destination = parts[0] == "library" ? .library : .project(String(parts[0]))
        assetID = String(parts[1])
    }
}

/// 用户可见的错误，文案为中文。
public struct ProjectStoreError: Error, LocalizedError, Equatable, Sendable {
    public enum Code: String, Sendable {
        case notEmpty            // 新建项目时文件夹非空
        case notAProject         // 缺少 .labs/project.json
        case newerFormat         // 格式版本高于本应用
        case locked              // 另一个进程正在写
        case missingFolder       // 书签与路径都找不到
        case unreadable          // 文件损坏或无法读取
        case tooLarge
        case unsupportedType
        case notFound
        case outsideRoot         // 路径越出集合根目录
    }
    public var code: Code
    public var message: String
    public init(_ code: Code, _ message: String) { self.code = code; self.message = message }
    public var errorDescription: String? { message }
}
