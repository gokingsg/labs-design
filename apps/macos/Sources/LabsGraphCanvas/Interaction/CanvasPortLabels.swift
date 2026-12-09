import AppKit

/// 端口说明默认隐藏（参考 Weavy，用户决定 2026-12-09）：
/// 1. 鼠标悬停到某节点任一端口时，该节点全部端口说明亮起；
/// 2. 拖拽连线时，画面中所有节点的端口说明都亮起。
/// 出现时按端口从上到下依次淡入并下落；隐藏时整体淡出。悬停离开端口后留一小段宽限，
/// 在同一节点的端口之间移动不会闪。
struct CanvasPortLabelReveal {
    /// 节点 → 说明亮起（visible）或开始淡出的时刻。
    var states: [String: (visible: Bool, since: CFTimeInterval)] = [:]
    /// 最近一次悬停离开端口：节点与时刻，用于宽限。
    var portLeave: (nodeID: String, at: CFTimeInterval)?

    /// 端口在节点内从上到下的次序（同高时输入在前），决定依次出现的先后。
    static func key(_ port: GraphCanvasPort) -> String { "\(port.direction == .input ? "in" : "out")|\(port.name)" }
    static func order(of node: CanvasNodeLayout) -> [String: Int] {
        let sorted = node.ports.sorted {
            $0.center.y != $1.center.y ? $0.center.y < $1.center.y : ($0.id.direction == .input && $1.id.direction == .output)
        }
        return Dictionary(sorted.enumerated().map { (key($0.element.id), $0.offset) }, uniquingKeysWith: { first, _ in first })
    }

    /// 说明的透明度 0…1 与下落进度 0…1（1 为到位）。
    func appearance(node: String, rank: Int, now: CFTimeInterval, theme: GraphCanvasTheme, reduceMotion: Bool) -> (alpha: CGFloat, progress: CGFloat) {
        guard let state = states[node] else { return (0, 0) }
        if reduceMotion { return state.visible ? (1, 1) : (0, 0) }
        let elapsed = now - state.since
        if state.visible {
            let t = (elapsed - Double(rank) * theme.portLabelStagger) / theme.portLabelRevealDuration
            let p = CGFloat(min(1, max(0, t)))
            let eased = 1 - (1 - p) * (1 - p) * (1 - p)
            return (eased, eased)
        }
        let fade = CGFloat(min(1, max(0, elapsed / theme.portLabelHideDuration)))
        return (1 - fade, 1)
    }

    /// 是否仍有动画在进行（决定是否继续刷新）。
    func animating(now: CFTimeInterval, ranks: [String: Int], theme: GraphCanvasTheme) -> Bool {
        if let leave = portLeave, now - leave.at < theme.portLabelHoverGrace { return true }
        return states.contains { id, state in
            let elapsed = now - state.since
            if state.visible { return elapsed < Double(ranks[id] ?? 0) * theme.portLabelStagger + theme.portLabelRevealDuration }
            return elapsed < theme.portLabelHideDuration
        }
    }
}

extension GraphCanvasView {
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// 当前应亮起说明的节点。
    func portLabelTargets(now: CFTimeInterval) -> Set<String> {
        if case .wire = editGesture { return Set(scene.nodes.map(\.id)) }
        var targets = Set<String>()
        if case .port(let port) = hoveredItem { targets.insert(port.nodeID) }
        if let leave = portLabels.portLeave, now - leave.at < theme.portLabelHoverGrace { targets.insert(leave.nodeID) }
        return targets
    }

    /// 悬停、连线拖拽变化后调用；动画进行中由计时器反复调用。
    func updatePortLabels(now: CFTimeInterval = CACurrentMediaTime()) {
        let targets = portLabelTargets(now: now)
        var changed = Set<String>()
        for id in targets where portLabels.states[id]?.visible != true {
            portLabels.states[id] = (true, now)
            changed.insert(id)
        }
        for (id, state) in portLabels.states where state.visible && !targets.contains(id) {
            portLabels.states[id] = (false, now)
            changed.insert(id)
        }
        // 淡出结束的节点移除记录。
        portLabels.states = portLabels.states.filter { $0.value.visible || now - $0.value.since < theme.portLabelHideDuration }
        if let leave = portLabels.portLeave, now - leave.at >= theme.portLabelHoverGrace { portLabels.portLeave = nil }
        let ranks = Dictionary(uniqueKeysWithValues: portLabels.states.keys.compactMap { id in
            scene.nodeByID[id].map { (id, $0.ports.count) }
        })
        let animating = !reduceMotion && portLabels.animating(now: now, ranks: ranks, theme: theme)
        for id in Set(portLabels.states.keys).union(changed) where animating || changed.contains(id) {
            invalidate(item: .node(id))
        }
        if animating, portLabelTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePortLabels() }
            }
            RunLoop.main.add(timer, forMode: .common)
            portLabelTimer = timer
        } else if !animating, let timer = portLabelTimer {
            timer.invalidate()
            portLabelTimer = nil
            // 收尾再画一帧，落到最终状态。
            for id in ranks.keys { invalidate(item: .node(id)) }
        }
    }

    /// 悬停目标变化：离开端口时记下宽限起点。
    func portHoverChanged(from old: GraphCanvasHit?, to new: GraphCanvasHit?) {
        if case .port(let leaving) = old {
            if case .port(let entering) = new, entering.nodeID == leaving.nodeID { portLabels.portLeave = nil }
            else { portLabels.portLeave = (leaving.nodeID, CACurrentMediaTime()) }
        }
        // 回到同一节点的端口时宽限作废；进入别的节点端口时，上一节点照常淡出。
        if case .port(let entering) = new, portLabels.portLeave?.nodeID == entering.nodeID { portLabels.portLeave = nil }
        updatePortLabels()
    }
}
