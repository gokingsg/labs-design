import AppKit
import Foundation
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// 画布运行环境：真实应用接钥匙串、账号会话与真实传输层；测试进程自动换成惰性环境，
/// 不读钥匙串、不发网络（与 `AlphaAccountCenter.shared` 的做法一致）。集成接线，2026-12-08。
struct CanvasRunEnvironment {
    var projectId: @MainActor () -> String
    var historyDirectory: URL
    var liveTransport: () -> AlphaTransport
    var credentials: () -> CredentialStore
    var executors: () -> [String: NodeExecutor]

    @MainActor static func live() -> CanvasRunEnvironment {
        if NSClassFromString("XCTestCase") != nil { return inert() }
        let center = AlphaAccountCenter.shared
        let session = center.login.accountSession
        let keychain = KeychainCredentialStore()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return CanvasRunEnvironment(
            projectId: { center.project },
            historyDirectory: support.appendingPathComponent("Labs Design/history", isDirectory: true),
            liveTransport: { URLSessionAlphaTransport(accountSession: session) },
            credentials: { AccountFallbackCredentialStore(tokens: keychain, session: { session.current.session }) },
            executors: StandardExecutors.all)
    }

    /// 测试安全网：真实运行一律报「未配置凭证」，不触网络与钥匙串。
    static func inert() -> CanvasRunEnvironment {
        CanvasRunEnvironment(
            projectId: { "4076" },
            historyDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("labs-design-canvas-inert", isDirectory: true),
            liveTransport: { MockAlphaTransport(fixtures: [:]) },
            credentials: { InMemoryCredentialStore() },
            executors: StandardExecutors.all)
    }
}

/// 角色凭证：先用导入的令牌（钥匙串），没有令牌时用项目默认工作流加账号会话。
/// 与设置页可用性检查（`AlphaAccessChecker.resolve`，源 `token || userAccess?.credential(workflowId)`）同一规则；
/// generate / refine 的统一工作流回退仍由 `RoleCredentials` 处理（它先查 canvas 角色）。
struct AccountFallbackCredentialStore: CredentialStore {
    var tokens: CredentialStore
    var session: @Sendable () -> String?

    func credential(role: String, project: String) -> (workflowId: String, credential: AlphaCredential)? {
        if let entry = tokens.credential(role: role, project: project) { return entry }
        guard let workflowId = AlphaAccessRoles.defaultWorkflows[project]?[role], !workflowId.isEmpty,
              let value = session(), AlphaSession.validCookie(value) else { return nil }
        return (workflowId, .account(session: value))
    }
}

/// 把运行器在后台线程的回调按顺序转到主线程。
private final class RunBridge: RunObserver, @unchecked Sendable {
    let status: @MainActor (String, RunStatus) -> Void
    let output: @MainActor (String, NodeOutput) -> Void
    init(status: @escaping @MainActor (String, RunStatus) -> Void, output: @escaping @MainActor (String, NodeOutput) -> Void) {
        self.status = status; self.output = output
    }
    func runner(_ id: String, status value: RunStatus) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.status(id, value) } }
    }
    func runner(_ id: String, output value: NodeOutput) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.output(id, value) } }
    }
    func runnerLog(_ line: String) {}
}

/// 画布运行：工具栏「模拟试跑」（整图，不调 Alpha）与属性栏「运行本节点」（单节点真实运行，
/// 等同网页版节点上的「生成本节点」）。运行器全部在后台任务执行，UI 线程只更新状态。
@MainActor
final class CanvasRunController: ObservableObject {
    enum Activity: Equatable { case simulate, node(String), live }

    @Published private(set) var statuses: [String: RunStatus] = [:]
    @Published private(set) var outputs: [String: NodeOutput] = [:]
    @Published private(set) var activity: Activity?

    let environment: CanvasRunEnvironment
    private let runner: WorkflowRunner
    private var cancellation: CancellationToken?
    /// 运行结束后写回节点参数（M1 的 value、selectedCand 等），由页面模型以命令方式落到文档。
    var applyPatches: ([String: [String: JSONValue?]]) -> Void = { _ in }
    var notify: (String) -> Void = { _ in }
    var didStart: (CanvasRunStart) -> Void = { _ in }
    var didFinish: (CanvasRunFinish) -> Void = { _ in }

    /// 仅恢复呈现态，不向运行器注入历史缓存，也不触发执行或参数写回。
    func restoreStoredOutputs(_ stored: [String: NodeOutput]) {
        guard !isRunning else { return }
        outputs = stored
        statuses = stored.mapValues(\.status)
    }

    init(environment: CanvasRunEnvironment) {
        self.environment = environment
        runner = WorkflowRunner(executors: environment.executors())
    }

    var isRunning: Bool { activity != nil }
    var projectId: String { environment.projectId() }

    func cancel() { cancellation?.cancel() }

    /// 清掉已删除节点的运行态。
    func prune(to ids: Set<String>) {
        if statuses.keys.contains(where: { !ids.contains($0) }) { statuses = statuses.filter { ids.contains($0.key) } }
        if outputs.keys.contains(where: { !ids.contains($0) }) { outputs = outputs.filter { ids.contains($0.key) } }
    }

    private func context(live: Bool, token: CancellationToken) -> RunContext {
        try? FileManager.default.createDirectory(at: environment.historyDirectory, withIntermediateDirectories: true)
        return RunContext(projectId: environment.projectId(), historyDirectory: environment.historyDirectory,
                          alpha: live ? environment.liveTransport() : MockAlphaTransport(fixtures: [:]),
                          cancellation: token,
                          credentials: live ? environment.credentials() : InMemoryCredentialStore())
    }

    private func bridge() -> RunBridge {
        RunBridge(status: { [weak self] id, status in self?.statuses[id] = status },
                  output: { [weak self] id, output in self?.outputs[id] = output })
    }

    /// engine.js `run`：整图按拓扑序串行，不调用 Alpha，结果一律为模拟。
    @discardableResult
    func simulate(_ document: GraphDocument) -> Task<Void, Never>? {
        runGraph(document, mode: .simulate)
    }

    /// 整图真实执行与模拟共用同一套登记；现有画布工具栏仍只触发模拟。
    @discardableResult
    func runGraph(_ document: GraphDocument, mode: RunMode) -> Task<Void, Never>? {
        guard !isRunning, !document.nodes.isEmpty else { return nil }
        let token = CancellationToken()
        cancellation = token
        activity = mode == .simulate ? .simulate : .live
        statuses = [:]
        let context = context(live: mode == .live, token: token)
        didStart(.init(mode: mode == .simulate ? .simulate : .live, nodeID: nil,
                       document: document, alphaProject: context.projectId))
        let observer = bridge()
        let runner = runner
        return Task { [weak self] in
            let outcome = await Task.detached {
                await runner.run(document: document, mode: mode, context: context, observer: observer)
            }.value
            await Task.yield()
            guard let self else { return }
            self.finish(outcome.paramPatches, event: .init(outputs: outcome.outputs, summary: outcome.summary))
            if mode == .simulate { self.notify(Self.summaryText(outcome.summary)) }
            else if let error = outcome.summary.error { self.notify(error) }
        }
    }

    /// 单节点真实运行（网页版「生成本节点」）。
    @discardableResult
    func runNode(_ id: String, in document: GraphDocument) -> Task<Void, Never>? {
        guard !isRunning, document.nodes.contains(where: { $0.id == id }) else { return nil }
        let token = CancellationToken()
        cancellation = token
        activity = .node(id)
        let context = context(live: true, token: token)
        didStart(.init(mode: .node, nodeID: id, document: document, alphaProject: context.projectId))
        let observer = bridge()
        let runner = runner
        return Task { [weak self] in
            let result = await Task.detached {
                await runner.runNode(id, document: document, context: context, observer: observer)
            }.value
            await Task.yield()
            guard let self else { return }
            // 运行器只对单节点回报状态，直达下游输出节点的推送在这里补上。
            for (target, output) in result.pushedOutputs {
                self.outputs[target] = output
                self.statuses[target] = output.status
            }
            self.outputs[id] = result.output
            self.statuses[id] = result.output.status
            let failed = result.output.status == .error
            let summary = RunSummary(ok: !failed, total: 1, failed: failed ? 1 : 0,
                                     review: result.output.status == .review ? 1 : 0,
                                     skipped: result.output.status == .skipped ? 1 : 0,
                                     cancelled: token.isCancelled, error: failed ? result.output.notes : nil)
            var outputs = result.pushedOutputs
            outputs[id] = result.output
            self.finish(result.paramPatch.isEmpty ? [:] : [id: result.paramPatch],
                        event: .init(outputs: outputs, summary: summary))
            if failed, let notes = result.output.notes { self.notify(notes) }
        }
    }

    private func finish(_ patches: [String: [String: JSONValue?]], event: CanvasRunFinish) {
        // 观察者回调经主队列排队，先让它们全部落地再结束本次运行。
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !patches.isEmpty { self.applyPatches(patches) }
                self.activity = nil
                self.cancellation = nil
                self.didFinish(event)
            }
        }
    }

    static func summaryText(_ summary: RunSummary) -> String {
        if let error = summary.error { return error }
        if summary.cancelled { return "运行已取消。" }
        var parts = ["\(summary.total) 个节点"]
        if summary.failed > 0 { parts.append("失败 \(summary.failed)") }
        if summary.review > 0 { parts.append("待复核 \(summary.review)") }
        if summary.skipped > 0 { parts.append("跳过 \(summary.skipped)") }
        return "模拟试跑完成：" + parts.joined(separator: "，") + "（模拟结果，未调用 Alpha）"
    }
}
