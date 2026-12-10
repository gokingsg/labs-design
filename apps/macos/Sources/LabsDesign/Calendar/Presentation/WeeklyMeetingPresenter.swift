import AppKit
import LabsCalendarCore
import SwiftUI

@MainActor
enum WeeklyMeetingPresenter {
    private static var current: WeeklyMeetingSession?

    static func present(items: [CalendarItem], week: CalendarDay) {
        let app = NSApplication.shared
        present(items: items, week: week, returningTo: app.keyWindow ?? app.mainWindow)
    }

    /// 显式指定来源窗口，便于在不激活应用的离屏测试中核对焦点恢复。
    static func present(items: [CalendarItem], week: CalendarDay, returningTo previousWindow: NSWindow?) {
        if let current {
            current.model.replace(items: items, week: week)
            current.show()
            return
        }
        let session = WeeklyMeetingSession(items: items, week: week, previousWindow: previousWindow)
        current = session
        session.show()
    }

    fileprivate static func finished(_ session: WeeklyMeetingSession, returningTo previousWindow: NSWindow?) {
        guard current === session else { return }
        current = nil
        // AppKit 发送 willClose 时演示窗口还未交出焦点。
        DispatchQueue.main.async { [weak previousWindow] in
            guard current == nil, let previousWindow, previousWindow.isVisible else { return }
            previousWindow.makeKeyAndOrderFront(nil)
        }
    }
}

@MainActor
private final class WeeklyMeetingSession: NSObject, NSWindowDelegate {
    private enum Phase { case windowed, entering, fullScreen, exiting }

    let model: WeeklyMeetingModel
    private let window: WeeklyMeetingWindow
    private weak var previousWindow: NSWindow?
    private let underTest = NSClassFromString("XCTestCase") != nil
    private var phase: Phase = .windowed
    private var closeAfterEntry = false
    private var showAfterExit = false

    init(items: [CalendarItem], week: CalendarDay, previousWindow: NSWindow?) {
        model = WeeklyMeetingModel(items: items, week: week)
        self.previousWindow = previousWindow
        window = WeeklyMeetingWindow(
            contentRect: NSRect(x: 0, y: 0, width: Labs.contentMaxWidth, height: 760),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        super.init()
        window.title = "周会演示"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.contentMinSize = NSSize(width: Labs.narrowWidth, height: Labs.settingsHeight)
        window.delegate = self
        window.onStep = { [weak self] delta in self?.model.step(weeks: delta) }
        window.contentView = NSHostingView(rootView: WeeklyMeetingView(model: model) { [weak self] in
            self?.window.performClose(nil)
        })
        if underTest {
            window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        } else {
            window.center()
        }
    }

    func show() {
        closeAfterEntry = false
        window.makeKeyAndOrderFront(nil)
        if phase == .exiting {
            showAfterExit = true
        } else if !underTest && phase == .windowed {
            phase = .entering
            window.toggleFullScreen(nil)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch phase {
        case .windowed: return true
        case .entering: closeAfterEntry = true
        case .fullScreen:
            phase = .exiting
            sender.toggleFullScreen(nil)
        case .exiting: showAfterExit = false
        }
        return false
    }

    func windowWillEnterFullScreen(_ notification: Notification) { phase = .entering }

    func windowDidEnterFullScreen(_ notification: Notification) {
        phase = .fullScreen
        if closeAfterEntry {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.phase == .fullScreen, self.closeAfterEntry else { return }
                self.closeAfterEntry = false
                self.window.performClose(nil)
            }
        }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        phase = .windowed
        if closeAfterEntry { window.close() }
    }

    func windowWillExitFullScreen(_ notification: Notification) { phase = .exiting }

    func windowDidExitFullScreen(_ notification: Notification) {
        phase = .windowed
        // 等系统把演示窗口从全屏空间移回后再关闭，不打断退出动画。
        if showAfterExit {
            showAfterExit = false
            DispatchQueue.main.async { [weak self] in self?.show() }
        } else {
            window.close()
        }
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        phase = .fullScreen
        showAfterExit = false
    }

    func windowWillClose(_ notification: Notification) {
        WeeklyMeetingPresenter.finished(self, returningTo: previousWindow)
    }
}

private final class WeeklyMeetingWindow: NSWindow {
    var onStep: ((Int) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            // 优先于焦点控件处理，投屏时滚动列表或聚焦按钮不会抢走周切换键。
            switch event.keyCode {
            case 53: performClose(nil); return // Esc
            case 123: onStep?(-1); return // 左方向键
            case 124: onStep?(1); return // 右方向键
            default: break
            }
        }
        super.sendEvent(event)
    }
}
