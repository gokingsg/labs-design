import Foundation
import LabsGraphCore

/// 整图/单节点调度器（docs/19 §4 PC05a、§3.7-3）。
///
/// - 模拟试跑（`engine.js run`）：拓扑序串行，不调用 Alpha，逐分支照搬 `runNode`。
/// - 真实运行：单节点（等同网页版节点上的「生成本节点」）与整图真实运行（原生新增）。
///   按 `NodeDefinition.executor` 分派：`.local` → 本地执行器，`.alpha(role)` → 执行器表，
///   `.unavailable` → `UnavailableExecutor`。执行器表可注入（PC05b 在集成时注册演示角色）。
/// - 上游缺失或出错时不调用执行器，直接给源文案错误；任一输入为模拟时输出标模拟并追加说明。
public final class WorkflowRunner {
    public struct Configuration: Sendable {
        /// 并发上限，默认 1（与网页版串行一致）；大于 1 时只有互不依赖的节点并行。
        public var concurrency: Int
        /// 模拟试跑是否保留源里的随机延迟（测试可关闭，不影响产出内容）。
        public var mockDelays: Bool
        public init(concurrency: Int = 1, mockDelays: Bool = true) {
            self.concurrency = max(1, concurrency)
            self.mockDelays = mockDelays
        }
    }

    public let registry: NodeRegistry
    public let configuration: Configuration
    private let local: NodeExecutor
    private let unavailable: NodeExecutor
    private let lock = NSLock()
    private var executors: [String: NodeExecutor]
    /// 跨运行保留的节点输出（对应网页版画布上的运行态），真实单节点运行的输入来源之一。
    private var storedOutputs: [String: NodeOutput] = [:]

    public init(registry: NodeRegistry = NodeCatalog.standard,
                executors: [String: NodeExecutor] = [:],
                local: NodeExecutor = LocalNodeExecutor(),
                unavailable: NodeExecutor = UnavailableExecutor(),
                configuration: Configuration = .init()) {
        self.registry = registry
        self.executors = executors
        self.local = local
        self.unavailable = unavailable
        self.configuration = configuration
    }

    /// 注册某 Alpha 角色的执行器（PC05b 的演示文稿执行器在集成时由此注册进来）。
    public func register(executor: NodeExecutor, forRole role: String) {
        lock.lock(); executors[role] = executor; lock.unlock()
    }

    public func storedOutput(for id: String) -> NodeOutput? {
        lock.lock(); defer { lock.unlock() }; return storedOutputs[id]
    }

    /// 清空跨运行保留的输出（加载新草稿时调用）。
    public func resetStoredOutputs() {
        lock.lock(); storedOutputs = [:]; lock.unlock()
    }

    private var storedOutputsSnapshot: [String: NodeOutput] {
        lock.lock(); defer { lock.unlock() }; return storedOutputs
    }

    private func executor(forRole role: String) -> NodeExecutor? {
        lock.lock(); defer { lock.unlock() }; return executors[role]
    }

    // MARK: - 计划

    struct Plan {
        var nodes: [GraphNode]
        var edges: [ExecutionEdge]
        var order: [String]
        var skipped: Int
        var unavailable: Set<String>
    }

    /// 执行投影与拓扑序（PC01 GraphRules；有环时整次运行失败，文案同源）。
    func plan(document: GraphDocument, mode: RunMode, unavailableNodeIDs: Set<String>) throws -> Plan {
        let skipped = document.nodes.filter { $0.data.bypass }.count
        var unavailable = unavailableNodeIDs
        for node in document.nodes {
            switch registry.definition(node.data.defId)?.executor {
            case .unavailable, .none:
                // 静态「未接入」只在真实运行剔除（registry.isNodeAvailable）；
                // 模拟试跑没有可用性概念，engine.js 的 run() 照样执行这些节点的分支。未知 def 交给逐节点报错。
                if mode == .live, registry.definition(node.data.defId) != nil { unavailable.insert(node.id) }
            case .alpha(let role):
                // 真实运行下角色未注册执行器视为不可用（不伪造结果）。
                if mode == .live, executor(forRole: role) == nil { unavailable.insert(node.id) }
            case .local:
                break
            }
        }
        let projection = GraphRules.executionGraph(document, registry: registry,
                                                   unavailableNodeIDs: unavailable, keepBlocked: true)
        let order = try GraphRules.topoSort(nodes: projection.nodes, executionEdges: projection.edges)
        return Plan(nodes: projection.nodes, edges: projection.edges, order: order,
                    skipped: skipped, unavailable: unavailable)
    }

    // MARK: - 整图运行

    @discardableResult
    public func run(document: GraphDocument, mode: RunMode, context: RunContext,
                    observer: (any RunObserver)? = nil,
                    unavailableNodeIDs: Set<String> = [],
                    only: Set<String>? = nil) async -> RunOutcome {
        let planned: Plan
        do {
            planned = try plan(document: document, mode: mode, unavailableNodeIDs: unavailableNodeIDs)
        } catch {
            let message = (error as? GraphRuleError)?.message ?? String(describing: error)
            observer?.runnerLog(message)
            return RunOutcome(summary: RunSummary(ok: false, total: 0, failed: 0,
                                                  skipped: document.nodes.filter { $0.data.bypass }.count,
                                                  cancelled: false, failures: [], error: message),
                              outputs: [:], paramPatches: [:])
        }
        let runSet = only ?? Set(planned.order)
        let order = planned.order.filter { runSet.contains($0) }
        let nodesById = Dictionary(planned.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let edgesByTarget = Dictionary(grouping: planned.edges, by: \.target)
        var deps: [String: Set<String>] = [:]
        var dependents: [String: [String]] = [:]
        for id in order {
            let set = Set(edgesByTarget[id]?.compactMap(\.source) ?? []).intersection(runSet)
            deps[id] = set
            for dep in set { dependents[dep, default: []].append(id) }
        }

        let state = RunState()
        let limit = configuration.concurrency
        let docNodes = Dictionary(document.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let typeErrors = incomingTypeErrors(document.edges, nodes: docNodes)

        await withTaskGroup(of: NodeRunResult.self) { group in
            var ready = order.filter { deps[$0]?.isEmpty ?? true }
            var running = 0
            var cancelled = false
            func enqueue(_ id: String, group: inout TaskGroup<NodeRunResult>) {
                guard let node = nodesById[id] else { return }
                // engine.js run()：执行前先回报 running（集成补充，2026-12-08）。
                observer?.runner(id, status: .running)
                group.addTask { await self.process(node: node, document: document, docNodes: docNodes,
                                                   edges: planned.edges, typeError: typeErrors[id], mode: mode, context: context,
                                                   state: state) }
                running += 1
            }
            var cursor = 0
            while cursor < ready.count, running < limit {
                enqueue(ready[cursor], group: &group); cursor += 1
            }
            while let result = await group.next() {
                running -= 1
                let finalOutput: NodeOutput
                if context.cancellation.isCancelled, result.output.status == .done {
                    // 取消时已在本轮中的节点：完成的结果按取消标记，后续节点不再开始。
                    finalOutput = NodeOutput(status: .error, notes: "运行已取消。", mock: false)
                } else {
                    finalOutput = result.output
                }
                if context.cancellation.isCancelled { cancelled = true }
                await state.record(result.nodeID, output: finalOutput, patch: result.paramPatch)
                observer?.runner(result.nodeID, output: finalOutput)
                observer?.runner(result.nodeID, status: finalOutput.status)
                if cancelled {
                    // 后续节点不再开始；已入队的任务仍会完成并按取消处理。
                    cursor = ready.count
                } else {
                    for next in dependents[result.nodeID] ?? [] {
                        guard var left = deps[next], left.contains(result.nodeID) else { continue }
                        left.remove(result.nodeID)
                        deps[next] = left
                        if left.isEmpty { ready.append(next) }
                    }
                    while cursor < ready.count, running < limit, !context.cancellation.isCancelled {
                        enqueue(ready[cursor], group: &group); cursor += 1
                    }
                }
            }
            if cancelled { await state.setCancelled() }
        }

        let summary = await state.summary(skipped: planned.skipped, total: order.count)
        let outputs = await state.outputs
        let patches = await state.paramPatches
        mergeStored(outputs)
        return RunOutcome(summary: summary, outputs: outputs, paramPatches: patches)
    }

    /// 从失败节点重试：只重跑它与其下游（原生新增，网页版没有整图重试）。
    @discardableResult
    public func retry(failedNodeID: String, document: GraphDocument, mode: RunMode, context: RunContext,
                      observer: (any RunObserver)? = nil,
                      unavailableNodeIDs: Set<String> = []) async -> RunOutcome {
        guard let planned = try? plan(document: document, mode: mode, unavailableNodeIDs: unavailableNodeIDs) else {
            return await run(document: document, mode: mode, context: context, observer: observer,
                             unavailableNodeIDs: unavailableNodeIDs, only: [failedNodeID])
        }
        let edgesBySource = Dictionary(grouping: planned.edges, by: \.source)
        var downstream: Set<String> = [failedNodeID]
        var queue = [failedNodeID]
        while let current = queue.popLast() {
            for edge in edgesBySource[current] ?? [] where !downstream.contains(edge.target) {
                downstream.insert(edge.target)
                queue.append(edge.target)
            }
        }
        return await run(document: document, mode: mode, context: context, observer: observer,
                         unavailableNodeIDs: unavailableNodeIDs, only: downstream)
    }

    // MARK: - 单节点真实运行（网页版「生成本节点」）

    public struct SingleNodeRunResult: Sendable {
        public var output: NodeOutput
        public var paramPatch: [String: JSONValue?]
        /// 真实结果直达下游 io.output 的推送输出（网页版 runM1Live/runM2Live 等的同步逻辑）。
        public var pushedOutputs: [String: NodeOutput]
    }

    /// 单节点运行前要先补跑的上游，按拓扑序返回（不含本节点）。
    /// 上游已有可用结果（本次会话的输出或可由参数直接得出）就不再往上追；
    /// 旁路、不可用节点由执行投影处理，不在这里补跑。用户实测 2026-12-09：不应要求手动按顺序逐个运行。
    public func upstreamNeedingRun(_ nodeID: String, document: GraphDocument, context: RunContext,
                                   unavailableNodeIDs: Set<String> = []) -> [String] {
        guard let planned = try? plan(document: document, mode: .live, unavailableNodeIDs: unavailableNodeIDs) else { return [] }
        let docNodes = Dictionary(document.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sources = Dictionary(grouping: planned.edges.filter { $0.source != nil }, by: { $0.target }).mapValues { $0.compactMap(\.source) }
        func usable(_ id: String) -> Bool {
            if let stored = storedOutput(for: id) { return stored.status != .error }
            guard let node = docNodes[id] else { return true }
            return RunnerInputs.synthesize(node: node, registry: registry, context: context,
                                           nodes: docNodes, edges: document.edges) != nil
        }
        var needed: Set<String> = []
        var queue = sources[nodeID] ?? []
        var seen: Set<String> = [nodeID]
        while let id = queue.popLast() {
            guard seen.insert(id).inserted, let node = docNodes[id], !node.data.bypass,
                  !planned.unavailable.contains(id), !usable(id) else { continue }
            needed.insert(id)
            queue += sources[id] ?? []
        }
        return planned.order.filter { needed.contains($0) }
    }

    @discardableResult
    public func runNode(_ nodeID: String, document: GraphDocument, context: RunContext,
                        observer: (any RunObserver)? = nil,
                        unavailableNodeIDs: Set<String> = []) async -> SingleNodeRunResult {
        let docNodes = Dictionary(document.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func failed(_ message: String) -> SingleNodeRunResult {
            let output = NodeOutput(status: .error, notes: message, mock: false)
            mergeStored([nodeID: output])
            observer?.runner(nodeID, output: output)
            observer?.runner(nodeID, status: .error)
            return SingleNodeRunResult(output: output, paramPatch: [:], pushedOutputs: [:])
        }
        guard let node = docNodes[nodeID] else { return failed("节点不存在。") }
        let typeErrors = incomingTypeErrors(document.edges, nodes: docNodes)
        if let error = typeErrors[nodeID] { return failed(error) }
        // bypass.js assertNodeEnabled：先不可用后跳过。
        let staticUnavailable = registry.definition(node.data.defId)?.executor == .unavailable
        let roleMissing: Bool
        if case .alpha(let role) = registry.definition(node.data.defId)?.executor {
            roleMissing = executor(forRole: role) == nil
        } else {
            roleMissing = false
        }
        if staticUnavailable || roleMissing || unavailableNodeIDs.contains(nodeID) {
            return failed("此节点在所选项目中尚未接入 Alpha 工作流。")
        }
        if node.data.bypass { return failed("节点已跳过，请先恢复节点再运行。") }
        guard registry.definition(node.data.defId) != nil else {
            return failed("未知节点类型:" + node.data.defId)
        }
        let plannedEdges = (try? plan(document: document, mode: .live, unavailableNodeIDs: unavailableNodeIDs))?.edges
            ?? GraphRules.executionEdges(nodes: document.nodes, edges: document.edges, registry: registry,
                                         unavailableNodeIDs: unavailableNodeIDs)
        let state = RunState()
        observer?.runner(nodeID, status: .running)
        let result = await process(node: node, document: document, docNodes: docNodes,
                                   edges: plannedEdges, typeError: nil, mode: .live, context: context, state: state)
        await state.record(nodeID, output: result.output, patch: result.paramPatch)
        observer?.runner(nodeID, output: result.output)
        observer?.runner(nodeID, status: result.output.status)
        var pushed: [String: NodeOutput] = [:]
        if result.output.status == .done {
            pushed = directPush(node: node, output: result.output, document: document,
                                edges: plannedEdges.filter { typeErrors[$0.target] == nil }, docNodes: docNodes)
            for (id, push) in pushed {
                observer?.runner(id, output: push)
                observer?.runner(id, status: push.status)
            }
        }
        var all = pushed
        all[nodeID] = result.output
        mergeStored(all)
        return SingleNodeRunResult(output: result.output, paramPatch: result.paramPatch, pushedOutputs: pushed)
    }

    private func mergeStored(_ outputs: [String: NodeOutput]) {
        lock.lock()
        for (id, output) in outputs { storedOutputs[id] = output }
        lock.unlock()
    }

    // MARK: - 逐节点处理

    struct NodeRunResult: Sendable {
        var nodeID: String
        var output: NodeOutput
        var paramPatch: [String: JSONValue?]
    }

    /// 查草稿原始边；执行投影可能已把旁路或不可用的源替换成虚拟边。
    private func incomingTypeErrors(_ edges: [GraphEdge], nodes: [String: GraphNode]) -> [String: String] {
        var errors: [String: String] = [:]
        for edge in edges where errors[edge.target] == nil {
            guard let from = nodes[edge.source].flatMap({ registry.definition($0.data.defId) }),
                  let to = nodes[edge.target].flatMap({ registry.definition(for: $0, edges: edges) }),
                  let output = from.outputs.first(where: { edge.sourceHandle == nil || $0.name == edge.sourceHandle }),
                  let input = to.inputs.first(where: { edge.targetHandle == nil || $0.name == edge.targetHandle }),
                  !registry.compatible(output.type, input.type) else { continue }
            errors[edge.target] = "连线类型不匹配：\(output.type.rawValue) → \(input.type.rawValue)，请改接或删除这条连线。"
        }
        return errors
    }

    private func process(node: GraphNode, document: GraphDocument, docNodes: [String: GraphNode],
                         edges: [ExecutionEdge], typeError: String?, mode: RunMode, context: RunContext,
                         state: RunState) async -> NodeRunResult {
        let nodeID = node.id
        if let typeError {
            return NodeRunResult(nodeID: nodeID, output: NodeOutput(status: .error, notes: typeError, mock: false), paramPatch: [:])
        }
        guard let def = registry.definition(node.data.defId) else {
            let output = NodeOutput(status: .error, notes: "未知节点类型:" + node.data.defId, mock: false)
            return NodeRunResult(nodeID: nodeID, output: output, paramPatch: [:])
        }
        // 收集输入（保持连线顺序）。
        var collected: [(port: String, items: [PortInput])] = []
        var problem = false
        for edge in edges where edge.target == nodeID {
            guard let source = edge.source else { problem = true; continue }
            let upstreamOutput: NodeOutput?
            switch mode {
            case .simulate:
                upstreamOutput = await state.output(for: source)
            case .live:
                if let fresh = await state.output(for: source) {
                    upstreamOutput = fresh
                } else if let stored = storedOutput(for: source) {
                    upstreamOutput = stored
                } else if let sourceNode = docNodes[source] {
                    upstreamOutput = RunnerInputs.synthesize(node: sourceNode, registry: registry,
                                                             context: context, nodes: docNodes, edges: document.edges)
                } else {
                    upstreamOutput = nil
                }
            }
            guard let upstreamOutput, upstreamOutput.status != .error else { problem = true; continue }
            guard var value = RunnerInputs.portValue(upstreamOutput, sourceHandle: edge.sourceHandle) else { continue }
            if let sourceNode = docNodes[source] {
                value = RunnerInputs.resolveSlideStyle(value, output: upstreamOutput, upstream: sourceNode)
            }
            if mode == .live, let sourceNode = docNodes[source],
               let targetDef = registry.definition(for: node, edges: document.edges),
               let port = targetDef.inputs.first(where: { $0.name == edge.targetHandle }),
               port.type == .image || port.type == .extra, !["io.output", "io.image"].contains(targetDef.id) {
                value = RunnerInputs.resolveFlowingImage(value, upstream: sourceNode)
            }
            let input = PortInput(value: value, sourceNode: source, sourcePort: edge.sourceHandle,
                                  mock: upstreamOutput.mock)
            if let index = collected.firstIndex(where: { $0.port == edge.targetHandle }) {
                collected[index].items.append(input)
            } else {
                collected.append((edge.targetHandle ?? "", [input]))
            }
        }
        if problem {
            let output = NodeOutput(status: .error,
                                    notes: "已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。",
                                    mock: false)
            return NodeRunResult(nodeID: nodeID, output: output, paramPatch: [:])
        }

        if context.cancellation.isCancelled {
            return NodeRunResult(nodeID: nodeID, output: NodeOutput(status: .error, notes: "运行已取消。", mock: false), paramPatch: [:])
        }

        var output: NodeOutput
        var patch: [String: JSONValue?] = [:]
        switch mode {
        case .simulate:
            let mock = MockRunExecutor(delays: configuration.mockDelays)
            output = await mock.run(node: node, def: def, inputs: collected, context: context)
        case .live:
            let chosen: NodeExecutor
            switch def.executor {
            case .local: chosen = local
            case .alpha(let role): chosen = executor(forRole: role) ?? unavailable
            case .unavailable: chosen = unavailable
            }
            do {
                var dict: [String: [PortInput]] = [:]
                for entry in collected { dict[entry.port] = entry.items }
                if let graphExecutor = chosen as? GraphNodeExecutor {
                    var snapshot = storedOutputsSnapshot
                    for (id, value) in await state.allOutputs() { snapshot[id] = value }
                    let graph = ExecutorGraph(nodes: docNodes, edges: edges, outputs: snapshot)
                    (output, patch) = try await graphExecutor.run(node: node, inputs: dict, graph: graph, context: context)
                } else if let patching = chosen as? PatchingNodeExecutor {
                    (output, patch) = try await patching.runWithPatch(node: node, inputs: dict, context: context)
                } else {
                    output = try await chosen.run(node: node, inputs: dict, context: context)
                }
                if output.status == .done, let usage = ExtraInputs.usage[def.id] {
                    output = output.noting(ExtraInputs(dict).ignoredNote(usesText: usage.text, usesImages: usage.images))
                }
            } catch {
                output = NodeOutput(status: .error, notes: runnerMessage(error), mock: false)
            }
        }
        // 模拟传染：任一输入为模拟时输出标模拟并追加说明（docs/19 §3.7-3）。
        if output.status == .done,
           collected.contains(where: { $0.items.contains(where: { $0.mock }) }), !output.mock {
            output.mock = true
            output.notes = (output.notes.map { $0 + "（上游含模拟数据，输出按模拟标记。）" }) ?? "上游含模拟数据，输出按模拟标记。"
        }
        return NodeRunResult(nodeID: nodeID, output: output, paramPatch: patch)
    }

    // MARK: - 真实结果直达下游 io.output（单节点真实运行）

    private func directPush(node: GraphNode, output: NodeOutput, document: GraphDocument,
                            edges: [ExecutionEdge], docNodes: [String: GraphNode]) -> [String: NodeOutput] {
        guard let value = output.result else { return [:] }
        var targets: [(id: String, value: JSONValue, type: PortType, status: RunStatus, notes: String?)] = []
        let downstream = edges.filter { $0.source == node.id }
        func outputTargets(from ids: [String], value: JSONValue, type: PortType, status: RunStatus, notes: String?) {
            for id in ids where docNodes[id]?.data.defId == "io.output" {
                targets.append((id, value, type, status, notes))
            }
        }
        switch node.data.defId {
        case "M1", "M2", "M2.finish":
            // realRun.js collectOutputIds：沿执行投影 BFS 找到全部 io.output。
            let bySource = Dictionary(grouping: edges, by: \.source)
            var outIds: [String] = []
            var queue = [node.id]
            var seen: Set<String> = [node.id]
            while let current = queue.popLast() {
                for edge in bySource[current] ?? [] where !seen.contains(edge.target) {
                    seen.insert(edge.target)
                    if docNodes[edge.target]?.data.defId == "io.output" { outIds.append(edge.target) }
                    queue.append(edge.target)
                }
            }
            let note = node.data.defId == "M1"
                ? "结果来自 M1 真实执行（直达显示；链路上的中间模块本次未真实运行）。"
                : "结果来自 M2 真实执行(直达显示;链路上的中间模块本次未真实运行)。"
            outputTargets(from: outIds, value: value, type: .any, status: .done, notes: note)
        case "image.fusion", "image.vectorize":
            outputTargets(from: downstream.map(\.target), value: value, type: .image,
                          status: .done, notes: output.notes)
        case "image.separate":
            for edge in downstream where docNodes[edge.target]?.data.defId == "io.output" {
                if let sliced = separationPortValue(value, edge.sourceHandle) {
                    targets.append((edge.target, sliced, .image, .done, output.notes))
                }
            }
        case "design.rationale":
            outputTargets(from: downstream.map(\.target), value: value, type: .text,
                          status: .done, notes: nil)
        default:
            break
        }
        var result: [String: NodeOutput] = [:]
        for target in targets {
            result[target.id] = NodeOutput(status: target.status, notes: target.notes,
                                           mock: output.mock, durationMs: output.durationMs,
                                           result: target.value, resultType: target.type)
        }
        return result
    }
}

/// 一次运行内共享的可变状态（并发安全）。
private actor RunState {
    var outputs: [String: NodeOutput] = [:]
    var paramPatches: [String: [String: JSONValue?]] = [:]
    var failed = 0
    var review = 0
    var cancelled = false
    var failures: [RunFailure] = []

    func output(for id: String) -> NodeOutput? { outputs[id] }

    func allOutputs() -> [String: NodeOutput] { outputs }

    func record(_ id: String, output: NodeOutput, patch: [String: JSONValue?]) {
        outputs[id] = output
        if !patch.isEmpty {
            var existing = paramPatches[id] ?? [:]
            for (key, value) in patch { existing[key] = value }
            paramPatches[id] = existing
        }
        if output.status == .error {
            failed += 1
            failures.append(RunFailure(nodeId: id, reason: output.notes ?? "执行失败。"))
        }
    }

    func setCancelled() { cancelled = true }

    func summary(skipped: Int, total: Int) -> RunSummary {
        RunSummary(ok: failed == 0 && !cancelled, total: total, failed: failed,
                   skipped: skipped, cancelled: cancelled, failures: failures)
    }
}
