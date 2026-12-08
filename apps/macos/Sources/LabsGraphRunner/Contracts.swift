import Foundation
import LabsGraphCore
import LabsAlpha

// docs/19 §3.3 执行契约（PC00）。调度器（拓扑排序、旁路、并发）由 PC05a 实现。

/// 协作式取消：执行器在等待网络或循环处检查 `isCancelled`。
public final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

public struct RunContext {
    public var projectId: String
    public var historyDirectory: URL
    public var alpha: AlphaTransport
    public var cancellation: CancellationToken
    /// 按「项目 × 角色」取工作流 id 与凭证（契约修订三）。真实运行注入 Keychain 存储（PC04），测试注入内存表。
    /// 取不到时执行器应报错「未配置…」，不得伪造结果。
    public var credentials: CredentialStore

    public init(projectId: String, historyDirectory: URL, alpha: AlphaTransport, cancellation: CancellationToken = CancellationToken(),
                credentials: CredentialStore = InMemoryCredentialStore()) {
        self.projectId = projectId; self.historyDirectory = historyDirectory; self.alpha = alpha; self.cancellation = cancellation
        self.credentials = credentials
    }
}

/// 一条连入输入端口的上游数据，带来源与模拟标记（docs/19 §3.7）。
public struct PortInput: Equatable, Sendable {
    public var value: JSONValue
    public var sourceNode: String
    public var sourcePort: String?
    /// 上游结果是否为模拟；调度器据此把下游输出也标为模拟。
    public var mock: Bool

    public init(value: JSONValue, sourceNode: String, sourcePort: String?, mock: Bool) {
        self.value = value; self.sourceNode = sourceNode; self.sourcePort = sourcePort; self.mock = mock
    }
}

/// 执行器只报告**自身**是否真实执行（`NodeOutput.mock`）。
/// 调度器（PC05a）负责：上游缺失或出错时不调用执行器、直接给出错误；
/// 任一输入 `mock == true` 时把输出 `mock` 置真并在 notes 追加说明。执行器不必自己合并上游标记。
public protocol NodeExecutor {
    /// inputs 以输入端口名为键；multi 端口可有多个上游，故为数组（单端口最多一项）。
    func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput
}

public protocol RunObserver: AnyObject {
    func runner(_ id: String, status: RunStatus)
    func runner(_ id: String, output: NodeOutput)
    func runnerLog(_ line: String)
}

/// 尚未接入执行器的节点：不伪造输出，直接跳过并说明原因。
/// 没有产生任何结果数据，因此 `mock = false`；界面按 skipped 显示「未接入」。
public struct UnavailableExecutor: NodeExecutor {
    public var reason: String

    public init(reason: String = "该节点尚未接入原生执行器，未运行。") { self.reason = reason }

    public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
        NodeOutput(status: .skipped, ports: [:], notes: reason, mock: false, durationMs: 0)
    }
}
