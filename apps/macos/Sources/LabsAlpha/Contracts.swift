import Foundation
import LabsGraphCore

// docs/19 §3.4 契约（PC00）。真实网络实现由 PC04 提供；没有账号时用 MockAlphaTransport 回放夹具。

public enum AlphaCredential: Equatable, Sendable {
    case token(String)                       // 按工作流隔离的 API 令牌
    case account(session: String)            // 账号会话；只存 Keychain（D3）
}

public enum AlphaRunStatus: String, Equatable, Sendable { case succeeded, aborted, failed }

/// 一次工作流运行的结果，字段与 node-canvas `readWorkflowStream` 的返回一致。
public struct AlphaRunResult: Equatable, Sendable {
    public var status: AlphaRunStatus
    public var outputs: [String: JSONValue]
    public var elapsedMs: Int?
    public var requestId: String?
    public var errorMessage: String?
    /// 来自回放夹具而非真实平台时为 true，上层必须据此把节点结果标为模拟。
    public var mock: Bool

    public init(status: AlphaRunStatus, outputs: [String: JSONValue] = [:], elapsedMs: Int? = nil,
                requestId: String? = nil, errorMessage: String? = nil, mock: Bool) {
        self.status = status; self.outputs = outputs; self.elapsedMs = elapsedMs
        self.requestId = requestId; self.errorMessage = errorMessage; self.mock = mock
    }

    /// 解析平台的 JSON 结果体（`{status, outputs, elapsed_time_ms, request_id, error:{message}}`）。
    public init(json: JSONValue, mock: Bool) {
        let raw = json["status"]?.stringValue ?? "succeeded"
        status = raw == "succeeded" || raw == "completed" ? .succeeded : (raw == "failed" ? .failed : .aborted)
        outputs = json["outputs"]?.objectValue ?? [:]
        elapsedMs = (json["elapsed_time_ms"] ?? json["duration_ms"])?.doubleValue.map(Int.init)
        requestId = json["request_id"]?.stringValue
        errorMessage = json["error"]?["message"]?.stringValue
        self.mock = mock
    }
}

/// 流式运行中的一帧：SSE 的 `event:` 名与 `data:` 负载。
public struct AlphaStreamEvent: Equatable, Sendable {
    public var name: String
    public var data: JSONValue
    /// 这一帧是否来自回放（契约修订四）：由传输层填写，`MockAlphaTransport` 为真，真实传输为假。
    /// 执行器收集中间帧（如 `node.debug`）拼出的结果，用它标注 `mock`，不得自行假定。
    public var mock: Bool

    public init(name: String, data: JSONValue, mock: Bool = false) { self.name = name; self.data = data; self.mock = mock }

    /// 终止帧结果，`mock` 取本帧的来源标记。
    public func terminalResult(requestId: String?) -> AlphaRunResult? { terminalResult(requestId: requestId, mock: mock) }

    /// 是否为终止帧；终止时给出结果。规则照搬 workflow-stream.js 的 `frame()`。
    public func terminalResult(requestId: String?, mock: Bool) -> AlphaRunResult? {
        let error = data["error"]
        let status = data["status"]?.stringValue
        if name == "workflow.completed", error == nil || error == .null, status == nil || status == "succeeded" || status == "completed" {
            return AlphaRunResult(status: .succeeded, outputs: data["outputs"]?.objectValue ?? [:],
                                  elapsedMs: (data["elapsed_time_ms"] ?? data["duration_ms"])?.doubleValue.map(Int.init),
                                  requestId: requestId ?? data["request_id"]?.stringValue, mock: mock)
        }
        // `auth.consent` 只是「已按用户先前选择自动放行」的通知，运行会继续，不是终止帧（Alpha 前端 handleAuthConsent 只弹提示）。
        let aborted = ["workflow.aborted", "workflow.failed", "workflow.error", "workflow.cancelled"]
        if name == "node.aborted" || name == "workflow.completed" || aborted.contains(name) || (name.hasPrefix("auth.") && name != "auth.consent") || name == "input.required" {
            let message = data["error"]?["message"]?.stringValue ?? data["message"]?.stringValue ?? name
            return AlphaRunResult(status: .aborted, requestId: requestId ?? data["request_id"]?.stringValue, errorMessage: message, mock: mock)
        }
        return nil
    }
}

/// 账号路径的状态与文案见 alpha-session.js；令牌路径见 index.js `checkAlphaToken`（missing / denied / accepted / unreachable）。
public enum AlphaAccessStatus: String, Equatable, Sendable {
    case accepted, accountExpired, webAppDisabled, accountDenied, noPublishedVersion, unreachable
    case missing                             // 令牌未配置
    case denied                              // 令牌被拒（HTTP 401 / 403）
}

public enum AlphaError: Error, Equatable, CustomStringConvertible {
    case noFixture(workflowId: String, operation: String)
    case fileNotFound(fileId: String)
    case invalidFixture(String)
    case aborted(String)

    public var description: String {
        switch self {
        case .noFixture(let id, let operation): return "回放夹具里没有工作流 \(id) 的 \(operation) 记录"
        case .fileNotFound(let id): return "找不到文件 \(id)"
        case .invalidFixture(let message): return "回放夹具格式错误：\(message)"
        case .aborted(let message): return message
        }
    }
}

public protocol AlphaTransport: Sendable {
    /// 传输是否只产生回放结果（契约修订四）。执行器对不经 `run`/`runStream` 的结果（如只上传下载）据此标注 `mock`。
    var producesMockResults: Bool { get }
    func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult
    func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error>
    func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String
    func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String)
    func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus
}

public protocol CredentialStore {
    func credential(role: String, project: String) -> (workflowId: String, credential: AlphaCredential)?
}

/// 内存凭证表，仅供测试与回放；真实凭证走 Keychain（PC04）。
public struct InMemoryCredentialStore: CredentialStore {
    public var entries: [String: (workflowId: String, credential: AlphaCredential)]

    public init(_ entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]) { self.entries = entries }

    public static func key(role: String, project: String) -> String { "\(project)/\(role)" }

    public func credential(role: String, project: String) -> (workflowId: String, credential: AlphaCredential)? {
        entries[Self.key(role: role, project: project)]
    }
}

extension AlphaTransport {
    public var producesMockResults: Bool { false }
}
