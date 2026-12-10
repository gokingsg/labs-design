// 移植自 work-flow js/calendar.js：attachDrag 的单次按下捕获、5 点判定与按下时冻结几何。
import AppKit
import SwiftUI
import LabsCalendarCore

/// 一个稳定的、透明的鼠标输入层。SwiftUI 条在重排时可以跨行消失或重现，输入层不随条重建。
/// 下面的 SwiftUI Button 仍负责键盘焦点和辅助功能操作。
struct CalendarPointerSurface: NSViewRepresentable {
    struct Press {
        let change: (CGPoint) -> Void
        let end: (CGPoint, Bool) -> Void
        let cancel: () -> Void
    }
    var begin: (CGPoint) -> Press?
    var hover: (CGPoint?) -> Void

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) { view.begin = begin; view.hover = hover }
    static func dismantleNSView(_ view: Surface, coordinator: ()) { view.abort() }

    final class Surface: NSView {
        var begin: ((CGPoint) -> Press?)?
        var hover: ((CGPoint?) -> Void)?
        private var tracking: NSTrackingArea?
        private var press: Press?
        private var anchorInWindow = CGPoint.zero
        private var crossedThreshold = false
        private var escapeMonitor: Any?

        override var isFlipped: Bool { true }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let newArea = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self)
            tracking = newArea
            addTrackingArea(newArea)
        }

        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseMoved(with event: NSEvent) { hover?(convert(event.locationInWindow, from: nil)) }
        override func mouseExited(with event: NSEvent) { hover?(nil) }

        override func mouseDown(with event: NSEvent) {
            abort()
            let origin = event.locationInWindow
            guard let next = begin?(convert(origin, from: nil)) else { return }
            anchorInWindow = origin; crossedThreshold = false; press = next
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in
                guard let self, key.window === window, key.keyCode == 53, press != nil else { return key }
                abort()
                return nil
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press else { return }
            updateThreshold(event.locationInWindow)
            if crossedThreshold { press.change(convert(event.locationInWindow, from: nil)) }
        }

        override func mouseUp(with event: NSEvent) {
            guard let press else { return }
            updateThreshold(event.locationInWindow)
            clear()
            press.end(convert(event.locationInWindow, from: nil), crossedThreshold)
            mouseMoved(with: event)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { abort() }
            super.viewWillMove(toWindow: newWindow)
        }

        private func updateThreshold(_ location: CGPoint) {
            crossedThreshold = crossedThreshold || CalendarDrag.passedThreshold(from: anchorInWindow, to: location)
        }

        func abort() {
            let previous = press
            clear()
            previous?.cancel()
        }

        private func clear() {
            press = nil
            if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
            escapeMonitor = nil
        }
    }
}
