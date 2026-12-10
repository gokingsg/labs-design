import AppKit
import LabsGraphCore

extension GraphCanvasView {
    private enum NodeAction: Int, CaseIterable {
        case bypass, duplicate, delete, inspect

        func title(bypassed: Bool) -> String {
            switch self {
            case .bypass: return bypassed ? "恢复" : "跳过"
            case .duplicate: return "复制"
            case .delete: return "删除"
            case .inspect: return "属性"
            }
        }

        /// 菜单文字前的图标（用户要求 2026-12-10）。
        func symbol(bypassed: Bool) -> String {
            switch self {
            case .bypass: return bypassed ? "arrow.uturn.backward" : "forward"
            case .duplicate: return "plus.square.on.square"
            case .delete: return "trash"
            case .inspect: return "slider.horizontal.3"
            }
        }
    }

    func menuNode(at location: CGPoint) -> CanvasNodeLayout? {
        guard viewportVisibleRect.contains(location) else { return nil }
        let point = canvasPoint(fromView: location)
        guard let node = scene.nodes.last(where: { $0.frame.contains(point) && $0.outline.contains(point) }),
              node.menuFrame.contains(point) else { return nil }
        return node
    }

    func nodeMenu(for node: CanvasNodeLayout) -> NSMenu {
        let menu = NSMenu()
        for action in NodeAction.allCases {
            let item = NSMenuItem(title: action.title(bypassed: node.node.data.bypass),
                                  action: #selector(performNodeMenuItem(_:)), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: action.symbol(bypassed: node.node.data.bypass), accessibilityDescription: nil)
            item.target = self
            item.tag = action.rawValue
            item.representedObject = node.id
            menu.addItem(item)
        }
        if selectedNodeIDs.count >= 2 {
            let item = NSMenuItem(title: "整理", action: #selector(tidySelectedNodes), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: nil)
            item.toolTip = "从左到右排列所选节点"
            item.target = self
            item.isEnabled = !layoutIsRunning
            if layoutIsRunning { item.toolTip = "运行中不可整理布局" }
            menu.autoenablesItems = false
            menu.addItem(.separator())
            menu.addItem(item)
        }
        return menu
    }

    @objc private func tidySelectedNodes() { tidyLayout(selectionOnly: true) }

    @objc func performNodeMenuItem(_ item: NSMenuItem) {
        guard let action = NodeAction(rawValue: item.tag), let id = item.representedObject as? String,
              let node = scene.nodeByID[id]?.node else { return }
        switch action {
        case .bypass: delegate?.canvas(self, apply: .setBypass([id], !node.data.bypass))
        case .delete: delegate?.canvas(self, apply: .removeNodes([id]))
        case .duplicate:
            var copy = node
            let prefix = NodeCatalog.idPrefix(for: node.data.defId)
            repeat { copy.id = GraphIDGenerator.shared.nextId(prefix) }
            while scene.nodeByID[copy.id] != nil || edgeIDs.contains(copy.id)
            copy.position.x += theme.duplicateOffset
            copy.position.y += theme.duplicateOffset
            delegate?.canvas(self, apply: .addNodes([copy]))
        case .inspect:
            setSelection(nodes: [id])
            onInspectNode?()
        }
    }
}
