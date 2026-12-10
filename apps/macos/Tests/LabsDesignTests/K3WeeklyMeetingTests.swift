import AppKit
import LabsCalendarCore
import SwiftUI
import XCTest
@testable import LabsDesign

final class K3WeeklyMeetingTests: XCTestCase {
    func testSortsByPriorityStartWeightAndTitle() {
        let items = [
            Self.item("secondary-later", start: "2026-12-09", priority: .secondary, order: 0),
            Self.item("missing-first", title: "Z"),
            Self.item("b", title: "B", order: 2),
            Self.item("earlier", start: "2026-12-07", order: 9),
            Self.item("a", title: "A", order: 2),
            Self.item("secondary-earlier", start: "2026-12-07", priority: .secondary),
            Self.item("missing-second", title: "A"),
            Self.item("first-weight", order: 1)
        ]
        XCTAssertEqual(WeeklyMeetingSchedule.items(items, for: Self.monday).map(\.id), [
            "earlier", "first-weight", "a", "b", "missing-first", "missing-second", "secondary-earlier", "secondary-later"
        ])
    }

    func testSortsByLevelBeforeDate() {
        let items = [
            Self.item("p3", start: "2026-12-07", level: .p3),
            Self.item("legacy-secondary", start: "2026-12-07", priority: .secondary),
            Self.item("p2-default", start: "2026-12-07"),
            Self.item("p1", start: "2026-12-10", level: .p1),
            Self.item("p0", start: "2026-12-11", level: .p0)
        ]
        XCTAssertEqual(WeeklyMeetingSchedule.items(items, for: Self.monday).map(\.id),
                       ["p0", "p1", "p2-default", "p3", "legacy-secondary"])
    }

    func testFiltersInclusiveWeekAndDeduplicatesAcrossDays() {
        let spanning = Self.item("spanning", start: "2026-12-01", end: "2026-12-16")
        let items = [
            Self.item("before", start: "2026-12-06"), spanning, spanning,
            Self.item("after", start: "2026-12-14"),
            Self.item("last-day", start: "2026-12-13"),
            Self.item("ends-monday", start: "2026-12-06", end: "2026-12-07"),
            Self.item("invalid", start: "2026-12-13", end: "2026-12-07")
        ]
        XCTAssertEqual(WeeklyMeetingSchedule.items(items, for: Self.monday).map(\.id), ["spanning", "ends-monday", "last-day"])
        XCTAssertTrue(WeeklyMeetingSchedule.items(items, for: Self.monday.adding(days: 21)).isEmpty)
        XCTAssertTrue(WeeklyMeetingSchedule.items([], for: Self.monday).isEmpty)
    }

    func testProjectionScalesWithScreenWidth() {
        XCTAssertEqual(WeeklyMeetingView.scale(for: 1280), 1)
        XCTAssertEqual(WeeklyMeetingView.scale(for: 1440), 1)
        XCTAssertEqual(WeeklyMeetingView.scale(for: 2560), 2560 / 1440, accuracy: 0.0001)
        XCTAssertEqual(WeeklyMeetingView.scale(for: 3840), 2)
    }

    func testDateLabels() throws {
        XCTAssertEqual(WeeklyMeetingSchedule.dateRange(from: Self.monday, through: Self.monday), "12 月 7 日")
        XCTAssertEqual(WeeklyMeetingSchedule.dateRange(from: Self.monday, through: Self.monday.adding(days: 6)), "12 月 7 日 — 12 月 13 日")
        let lastDay = try XCTUnwrap(CalendarDay("2026-12-31"))
        XCTAssertEqual(WeeklyMeetingSchedule.dateRange(from: lastDay, through: lastDay.adding(days: 1)),
                       "2026 年 12 月 31 日 — 2027 年 1 月 1 日")
    }

    @MainActor
    func testPresenterReusesWindowAndHandlesKeys() async throws {
        let app = NSApplication.shared
        let source = K3SourceWindow(contentRect: NSRect(x: -6000, y: -6000, width: 400, height: 300),
                                    styleMask: [.titled], backing: .buffered, defer: false)
        source.isReleasedWhenClosed = false
        source.orderFrontRegardless()
        defer { source.close() }
        // 编译时核对可直赋给 CalendarServices 的函数类型，不改全局接线。
        let present: ([CalendarItem], CalendarDay) -> Void = WeeklyMeetingPresenter.present
        WeeklyMeetingPresenter.present(items: [Self.item("old")], week: Self.monday, returningTo: source)
        let window = try XCTUnwrap(Self.visiblePresentations(in: app).first)
        defer { if window.isVisible { window.performClose(nil) } }
        let host = try XCTUnwrap(window.contentView as? NSHostingView<WeeklyMeetingView>)
        let model = host.rootView.model
        XCTAssertEqual(model.items.map(\.id), ["old"])
        XCTAssertFalse(window.styleMask.contains(.fullScreen))

        present([Self.item("previous", start: "2026-12-06"), Self.item("current"),
                 Self.item("next", start: "2026-12-14")], Self.monday)
        XCTAssertEqual(Self.visiblePresentations(in: app), [window])
        XCTAssertEqual(model.items.map(\.id), ["current"])

        try Self.send(123, to: window) // ←
        XCTAssertEqual(model.week, Self.monday.adding(days: -7))
        XCTAssertEqual(model.items.map(\.id), ["previous"])
        try Self.send(124, to: window) // →
        XCTAssertEqual(model.week, Self.monday)
        XCTAssertEqual(model.items.map(\.id), ["current"])
        try Self.send(124, to: window)
        XCTAssertEqual(model.week, Self.monday.adding(days: 7))
        XCTAssertEqual(model.items.map(\.id), ["next"])
        try Self.send(53, to: window) // Esc
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(Self.visiblePresentations(in: app).isEmpty)
        // 焦点恢复延后一轮主队列，避免和 AppKit 正在进行的关窗竞争。
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(source.keyRequests, 1, "离屏进程不抢系统焦点，核对演示器向原窗口请求恢复 key")
    }

    @MainActor
    func testExitButtonAndSystemFullScreenExit() async throws {
        let app = NSApplication.shared
        WeeklyMeetingPresenter.present(items: [], week: Self.monday)
        let first = try XCTUnwrap(Self.visiblePresentations(in: app).first)
        let host = try XCTUnwrap(first.contentView as? NSHostingView<WeeklyMeetingView>)
        host.rootView.onExit()
        XCTAssertFalse(first.isVisible)

        WeeklyMeetingPresenter.present(items: [], week: Self.monday)
        let second = try XCTUnwrap(Self.visiblePresentations(in: app).first)
        defer { if second.isVisible { second.close() } }
        XCTAssertFalse(first === second)
        let delegate = try XCTUnwrap(second.delegate)
        // 离屏模拟绿钮或系统快捷键退出时 AppKit 的通知顺序，不执行真实空间切换。
        delegate.windowWillExitFullScreen?(Notification(name: NSWindow.willExitFullScreenNotification, object: second))
        second.performClose(nil)
        XCTAssertTrue(second.isVisible, "退出动画完成前不能关窗")
        delegate.windowDidExitFullScreen?(Notification(name: NSWindow.didExitFullScreenNotification, object: second))
        XCTAssertFalse(second.isVisible)
    }

    private static let monday = CalendarDay(year: 2026, month: 12, day: 7)

    private static func item(_ id: String, title: String? = nil, start: String = "2026-12-08", end: String? = nil,
                             priority: CalendarItemPriority = .primary, order: Double? = nil,
                             level: CalendarItemLevel? = nil) -> CalendarItem {
        CalendarItem(id: id, title: title ?? id, url: "https://example.invalid/", start: start, end: end ?? start,
                     priority: priority, color: CalendarPalette.defaults[0].hex, owner: "林岚", order: order, level: level)
    }

    @MainActor
    private static func visiblePresentations(in app: NSApplication) -> [NSWindow] {
        app.windows.filter { $0.isVisible && $0.contentView is NSHostingView<WeeklyMeetingView> }
    }

    @MainActor
    private static func send(_ keyCode: UInt16, to window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, characters: "",
                                                 charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }
}

private final class K3SourceWindow: NSWindow {
    private(set) var keyRequests = 0

    override func makeKeyAndOrderFront(_ sender: Any?) {
        keyRequests += 1
        super.makeKeyAndOrderFront(sender)
    }
}
