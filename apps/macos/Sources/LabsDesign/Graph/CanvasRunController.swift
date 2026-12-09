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

    // 同一画布的项目会话共用宿主解析器，包括 attach 后才创建的会话。
    final class AssetResolution {
        @MainActor var resolve: (@Sendable (String) throws -> String)?
    }
    let assetResolution = AssetResolution()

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
    var resolveAsset: (@Sendable (String) throws -> String)? {
        get { environment.assetResolution.resolve }
        set { environment.assetResolution.resolve = newValue }
    }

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
        let resolve = resolveAsset
        return Task { [weak self] in
            do {
                let outcome = try await Task.detached {
                    let expanded = try Self.expand(document, resolve: resolve)
                    return await runner.run(document: expanded, mode: mode, context: context, observer: observer)
                }.value
                await Task.yield()
                guard let self else { return }
                self.finish(outcome.paramPatches, event: .init(outputs: outcome.outputs, summary: outcome.summary))
                if mode == .simulate { self.notify(Self.summaryText(outcome.summary)) }
                else if let error = outcome.summary.error { self.notify(error) }
            } catch {
                self?.failExpansion(error, target: nil, mock: mode == .simulate)
            }
        }
    }

    /// 单节点真实运行（网页版「生成本节点」）；缺结果的上游先自动补跑。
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
        let titles = Dictionary(document.nodes.map { node in
            (node.id, NodeCatalog.standard.definition(node.data.defId)?.title ?? node.data.defId)
        }, uniquingKeysWith: { first, _ in first })
        let enqueue: @MainActor @Sendable ([String]) -> Void = { [weak self] upstream in
            guard let self else { return }
            for step in upstream + [id] { self.statuses[step] = .queued }
            if !upstream.isEmpty {
                self.notify("先运行上游：" + upstream.map { titles[$0] ?? $0 }.joined(separator: "、") + "，完成后再运行本节点。")
            }
        }
        let resolve = resolveAsset
        let planned: [String]?
        if AssetReferenceExpansion.references(in: document).isEmpty {
            // 没有引用时仍立即显示排队状态。
            let upstream = runner.upstreamNeedingRun(id, document: document, context: context)
            enqueue(upstream)
            planned = upstream
        } else {
            statuses[id] = .queued
            planned = nil
        }
        return Task { [weak self] in
            // 先补跑还没有可用结果的上游（按拓扑序），再跑本节点；任一上游失败就停在那里。
            typealias Step = (String, WorkflowRunner.SingleNodeRunResult)
            let upstream: [String]
            let steps: [Step]
            do {
                (upstream, steps) = try await Task.detached { () -> ([String], [Step]) in
                    let expanded: GraphDocument
                    let upstream: [String]
                    if let planned {
                        expanded = document
                        upstream = planned
                    } else {
                        expanded = try Self.expand(document, resolve: resolve)
                        upstream = runner.upstreamNeedingRun(id, document: expanded, context: context)
                        await enqueue(upstream)
                    }
                    var done: [Step] = []
                    for step in upstream + [id] {
                        if token.isCancelled { break }
                        let result = await runner.runNode(step, document: expanded, context: context, observer: observer)
                        done.append((step, result))
                        if step != id, result.output.status == .error { break }
                    }
                    return (upstream, done)
                }.value
            } catch {
                self?.failExpansion(error, target: id, mock: false)
                return
            }
            await Task.yield()
            guard let self else { return }
            var outputs: [String: NodeOutput] = [:]
            var patches: [String: [String: JSONValue?]] = [:]
            for (step, result) in steps {
                // 运行器只对单节点回报状态，直达下游输出节点的推送在这里补上。
                for (target, output) in result.pushedOutputs {
                    self.outputs[target] = output
                    self.statuses[target] = output.status
                    outputs[target] = output
                }
                self.outputs[step] = result.output
                self.statuses[step] = result.output.status
                outputs[step] = result.output
                if !result.paramPatch.isEmpty { patches[step] = result.paramPatch }
            }
            // 取消或上游失败后没跑到的节点，去掉「排队中」。
            for step in upstream + [id] where !steps.contains(where: { $0.0 == step }) {
                if self.statuses[step] == .queued { self.statuses[step] = self.outputs[step]?.status }
            }
            let results = steps.map(\.1.output)
            let failedStep = steps.first { $0.1.output.status == .error }
            var error = failedStep?.1.output.notes
            if let failedStep, failedStep.0 != id {
                error = "上游节点「\(titles[failedStep.0] ?? failedStep.0)」运行失败：" + (error ?? "未知错误")
            }
            let summary = RunSummary(ok: failedStep == nil, total: steps.count,
                                     failed: results.filter { $0.status == .error }.count,
                                     review: results.filter { $0.status == .review }.count,
                                     skipped: results.filter { $0.status == .skipped }.count,
                                     cancelled: token.isCancelled, error: error)
            self.finish(patches, event: .init(outputs: outputs, summary: summary))
            if let error { self.notify(error) }
        }
    }

    private nonisolated static func expand(_ document: GraphDocument,
                                           resolve: (@Sendable (String) throws -> String)?) throws -> GraphDocument {
        try AssetReferenceExpansion.expand(document) { reference in
            guard let resolve else { throw CanvasFileError("项目存储不可用") }
            return try resolve(reference)
        }
    }

    private func failExpansion(_ error: Error, target: String?, mock: Bool) {
        var failed = Set([target].compactMap { $0 })
        let message: String
        if let failure = error as? AssetReferenceExpansion.Failure {
            failed.insert(failure.nodeID)
            // 去掉原错误末尾已存在的句号，避免提示里出现两个句号。
            let reason = failure.underlyingError.localizedDescription
            message = "参考图「\(failure.reference)」找不到：\(reason.hasSuffix("。") ? String(reason.dropLast()) : reason)。可在节点里重新选择。"
        } else {
            message = error.localizedDescription
        }
        let output = NodeOutput(status: .error, notes: message, mock: mock)
        for id in failed {
            statuses[id] = .error
            outputs[id] = output
        }
        let summary = RunSummary(ok: false, total: failed.count, failed: failed.count, review: 0,
                                 skipped: 0, cancelled: false, error: message)
        finish([:], event: .init(outputs: Dictionary(uniqueKeysWithValues: failed.map { ($0, output) }), summary: summary))
        notify(message)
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
