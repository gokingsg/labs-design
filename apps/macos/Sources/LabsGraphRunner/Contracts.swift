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

    public init(projectId: String, historyDirectory: URL, alpha: AlphaTransport, cancellation: CancellationToken = CancellationToken()) {
        self.projectId = projectId; self.historyDirectory = historyDirectory; self.alpha = alpha; self.cancellation = cancellation
    }
}

public protocol NodeExecutor {
    /// inputs 以输入端口名为键；multi 端口可有多个上游，故为数组。
    func run(node: GraphNode, inputs: [String: [JSONValue]], context: RunContext) async throws -> NodeOutput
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

    public func run(node: GraphNode, inputs: [String: [JSONValue]], context: RunContext) async throws -> NodeOutput {
        NodeOutput(status: .skipped, ports: [:], notes: reason, mock: false, durationMs: 0)
    }
}
