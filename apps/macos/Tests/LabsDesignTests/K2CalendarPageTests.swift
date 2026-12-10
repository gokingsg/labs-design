import AppKit
import Foundation
import LabsCalendarCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class K2CalendarPageTests: XCTestCase {
    private let today = CalendarDay("2026-03-11")!
    private let owner = "林岚"

    func testLoadNavigationMembersAndPermissions() async throws {
        let own = item("设计", people: ["周宁", "林岚"])
        let shared = item("协作", owner: "李可", people: [owner, "周宁"])
        let repository = InMemoryCalendarRepository(items: [own, shared])
        let model = makeModel(repository)
        await model.reload(); await model.waitForLayout()
        XCTAssertTrue(model.loaded)
        XCTAssertEqual(model.members, ["周宁", "李可"])
        XCTAssertEqual(model.rows.map(\.id), [today.weekStart])
        XCTAssertEqual(model.rows[0].layout.segments.count, 2)
        XCTAssertTrue(model.canEdit(own)); XCTAssertFalse(model.canEdit(shared))
        model.open(.item(own))
        if case .details(.item(let value)) = model.dialog { XCTAssertEqual(value.id, own.id) }
        else { XCTFail("点时间条先显示预览") }
        model.dialog = nil
        model.edit(own)
        XCTAssertNil(model.dialog, "先关掉预览")
        model.dialogDismissed()
        if case .editor(let value) = model.dialog { XCTAssertEqual(value.id, own.id) } else { XCTFail("预览关闭后打开编辑") }
        model.dialog = nil
        model.edit(shared); model.dialogDismissed()
        XCTAssertNil(model.dialog, "他人主责的排期不能编辑")
        model.open(.item(shared))
        if case .details(.item(let value)) = model.dialog { XCTAssertEqual(value.id, shared.id) }
        else { XCTFail("参与者只能看详情") }
        model.dialog = nil

        model.step(1); await model.waitForLayout()
        XCTAssertEqual(model.cursor, today.adding(days: 7))
        model.step(-1); XCTAssertEqual(model.cursor, today)
        model.setMode(.month); await model.waitForLayout()
        XCTAssertEqual(model.rows.count, 6)
        model.step(-1); await model.waitForLayout()
        XCTAssertEqual(model.cursor.text, "2026-02-01")
        XCTAssertEqual(model.rows.count, 5)
        model.step(1); await model.waitForLayout()
        XCTAssertEqual(model.cursor.text, "2026-03-01")
        model.goToToday(); await model.waitForLayout()
        XCTAssertEqual(model.cursor, today)
        model.selectMember("周宁"); await model.waitForLayout()
        XCTAssertFalse(model.canEdit(own))
        model.newItem(CalendarDayRange(today, today))
        XCTAssertNil(model.dialog)
        model.open(.item(own))
        if case .details = model.dialog {} else { XCTFail("成员视图只读") }
        model.dialog = nil
        model.selectMember(nil)
        XCTAssertEqual(model.mode, .month)
        XCTAssertEqual(model.cursor, today)
    }

    func testSaveDateChangeReorderDeleteAndErrors() async throws {
        let repository = K2RecordingRepository()
        let model = makeModel(repository)
        await model.reload()
        model.newItem(CalendarDayRange(today, today.adding(days: 2)))
        guard case .editor(var blank) = model.dialog else { return XCTFail("缺少草稿") }
        XCTAssertTrue(blank.id.isEmpty)
        XCTAssertEqual(blank.type, .design); XCTAssertEqual(blank.priority, .primary)
        XCTAssertEqual(blank.level, .p2)
        XCTAssertEqual(blank.color, CalendarPalette.defaults[0].hex)
        XCTAssertEqual(blank.fromTime, "14:00"); XCTAssertEqual(blank.toTime, "15:00")
        XCTAssertTrue(model.items.isEmpty)
        var messages: [String] = []
        do { try await model.save(blank) { messages.append($0) }; XCTFail("不允许保存空标题") }
        catch let error as CalendarStoreError { XCTAssertEqual(messages, [error.description]) }

        blank.title = "新设计"; blank.url = "https://example.com/design"; blank.participants = ["新成员"]
        try await model.save(blank, notify: { _ in XCTFail("保存不应报错") })
        model.dialog = nil
        let saved = try XCTUnwrap(model.items.first)
        XCTAssertFalse(saved.id.isEmpty); XCTAssertEqual(model.members, ["新成员"])
        XCTAssertEqual(saved.start, today.text)
        XCTAssertEqual(saved.end, today.adding(days: 2).text)

        let originalRange = CalendarDayRange(today, today.adding(days: 2))
        let newRange = originalRange.shifted(by: 8)
        try await model.commitDrag(saved, CalendarLiveRange(id: saved.id, range: newRange, order: 2))
        XCTAssertEqual(model.items.first?.start, newRange.start.text)
        let moved = try XCTUnwrap(model.items.first)
        try await model.commitDrag(moved, CalendarLiveRange(id: saved.id, range: newRange, order: -1))
        XCTAssertEqual(model.items.first?.order, -1)
        try await model.commitDrag(moved, CalendarLiveRange(id: saved.id, range: newRange, order: moved.order))
        try await model.delete(moved, notify: { _ in XCTFail("删除不应报错") })
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertEqual(repository.writes, [.save, .save, .save, .reorder, .delete])
        XCTAssertFalse(repository.calledOnMain)
    }

    func testConflictReloadsNewVersionWithoutOverwritingIt() async throws {
        let repository = InMemoryCalendarRepository(items: [item("并发")])
        let model = makeModel(repository)
        await model.reload()
        let stale = try XCTUnwrap(model.items.first)
        var newer = stale
        newer.title = "另一个窗口的安排"
        let revised = try await Task.detached { [newer, owner] in try repository.save(newer, owner: owner) }.value
        var messages: [String] = []
        do {
            try await model.commitDrag(stale, .init(id: stale.id, range: CalendarDayRange(today, today), order: 1)) { messages.append($0) }
            XCTFail("应当报告版本冲突")
        } catch let issue as CalendarStoreError { XCTAssertEqual(issue, .conflict) }
        XCTAssertEqual(messages, [CalendarStoreError.conflict.description])
        XCTAssertEqual(model.items.first, revised)
    }

    func testObservationReloadsBackgroundChange() async throws {
        let repository = K2RecordingRepository()
        let model = makeModel(repository)
        let observing = Task { await model.observe { _ in XCTFail("观察时不应报错") } }
        defer { observing.cancel() }
        try await waitUntil { model.loaded }
        var blank = item("其它窗口")
        blank.id = ""
        let saved = try await Task.detached { [blank, owner] in try repository.save(blank, owner: owner) }.value
        try await waitUntil { model.items == [saved] }
        XCTAssertGreaterThan(repository.loadCount, 1)
        XCTAssertFalse(repository.calledOnMain)
    }

    func testDragPreviewCancelCreationAndExpandedRowLock() async throws {
        let records = (0..<4).map { item("重叠\($0)", order: Double($0)) }
        let repository = K2RecordingRepository(items: records)
        let model = makeModel(repository)
        model.setMode(.month)
        await model.reload(); await model.waitForLayout()
        let sourceRow = try XCTUnwrap(model.rows.first { $0.id == today.weekStart })
        model.toggleRow(sourceRow)
        XCTAssertEqual(model.expanded, sourceRow.id)
        let geometry = CalendarDragGeometry(width: 700, barsTop: 30, laneHeight: 20, rows: [
            .init(weekStart: today.weekStart, top: 0, bottom: 100),
            .init(weekStart: today.weekStart.adding(days: 7), top: 100, bottom: 200)
        ])
        let anchor = try XCTUnwrap(geometry.hit(at: CGPoint(x: 10, y: 34)))
        let target = try XCTUnwrap(geometry.hit(at: CGPoint(x: 345, y: 180)))
        model.preview(.init(source: .entry(records[0], .move), anchor: anchor, target: target))
        await model.waitForLayout()
        XCTAssertFalse(model.rows.first { $0.id == anchor.weekStart }!.layout.segments.contains { $0.id == .item(records[0].id) })
        XCTAssertTrue(model.rows.first { $0.id == target.weekStart }!.layout.segments.contains { $0.id == .item(records[0].id) })
        model.cancelDrag(); await model.waitForLayout()
        XCTAssertTrue(model.rows.first { $0.id == anchor.weekStart }!.layout.segments.contains { $0.id == .item(records[0].id) })
        XCTAssertTrue(repository.writes.isEmpty)

        let creation = CalendarPageModel.DragEdit(source: .create, anchor: anchor, target: target)
        model.preview(creation); await model.waitForLayout()
        XCTAssertEqual(model.rows.flatMap(\.layout.segments).filter { $0.id == .draft }.count, 2)
        await model.finish(creation, notify: { _ in XCTFail("草稿不应触发写入") })
        await model.waitForLayout()
        guard case .editor(let editor) = model.dialog else { return XCTFail("松手须打开编辑器") }
        XCTAssertTrue(editor.id.isEmpty)
        XCTAssertEqual(editor.start, anchor.day.text); XCTAssertEqual(editor.end, target.day.text)
        model.toggleRow(sourceRow)
        XCTAssertEqual(model.expanded, sourceRow.id)
        model.dialog = nil
        model.toggleRow(sourceRow)
        XCTAssertNil(model.expanded)
        XCTAssertTrue(repository.writes.isEmpty)
        XCTAssertFalse(model.rows.flatMap(\.layout.segments).contains { $0.id == .draft })
    }

    func testMissingStoreDoesNotLoadOrMakeDraft() async throws {
        let model = makeModel(nil)
        await model.reload()
        model.newItem(CalendarDayRange(today, today), fromToolbar: true)
        XCTAssertFalse(model.hasRepository)
        XCTAssertFalse(model.loaded)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertNil(model.dialog)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("日历刷新超时")
    }

    private func item(_ title: String, owner: String = "林岚", people: [String] = [], order: Double? = nil) -> CalendarItem {
        CalendarItem(id: title, title: title, url: "https://example.com/", start: today.weekStart.text,
            end: today.text, color: CalendarPalette.defaults[0].hex, owner: owner, participants: people, order: order)
    }

    private func makeModel(_ repository: (any CalendarRepository)?) -> CalendarPageModel {
        let date = today
        return CalendarPageModel(repository: repository, owner: owner, today: { date })
    }
}

private final class K2RecordingRepository: CalendarRepository, @unchecked Sendable {
    enum Write { case save, reorder, delete }
    private let backing: InMemoryCalendarRepository
    private let lock = NSLock()
    private var recorded: [Write] = []
    private var mainThread = false
    private var loads = 0

    var writes: [Write] { lock.withLock { recorded } }
    var calledOnMain: Bool { lock.withLock { mainThread } }
    var loadCount: Int { lock.withLock { loads } }

    init(items: [CalendarItem] = []) { backing = InMemoryCalendarRepository(items: items) }

    func load() throws -> [CalendarItem] {
        lock.withLock { loads += 1; mainThread = mainThread || Thread.isMainThread }
        return try backing.load()
    }
    func save(_ item: CalendarItem, owner: String) throws -> CalendarItem {
        record(.save); return try backing.save(item, owner: owner)
    }
    func delete(id: String, owner: String) throws {
        record(.delete); try backing.delete(id: id, owner: owner)
    }
    func reorder(id: String, order: Double, owner: String) throws -> CalendarItem {
        record(.reorder); return try backing.reorder(id: id, order: order, owner: owner)
    }
    func observe(_ handler: @escaping @Sendable () -> Void) -> CalendarObservation {
        lock.withLock { mainThread = mainThread || Thread.isMainThread }
        return backing.observe(handler)
    }
    private func record(_ change: Write) {
        lock.withLock { recorded.append(change); mainThread = mainThread || Thread.isMainThread }
    }

    @MainActor func testMeetingDurationText() {
        XCTAssertEqual(CalendarVisuals.duration("14:00", "15:00"), "1小时")
        XCTAssertEqual(CalendarVisuals.duration("14:00", "15:30"), "1.5小时")
        XCTAssertEqual(CalendarVisuals.duration("09:15", "10:00"), "45分钟")
        XCTAssertEqual(CalendarVisuals.duration("10:00", "12:20"), "2.33小时")
        XCTAssertNil(CalendarVisuals.duration("15:00", "14:00"))
        XCTAssertNil(CalendarVisuals.duration("", "14:00"))
        XCTAssertEqual(CalendarVisuals.clock(CalendarVisuals.minutes("09:30")! + 90), "11:00")
    }

}
