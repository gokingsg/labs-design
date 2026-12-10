import Foundation
import LabsCalendarCore
import XCTest

final class K2CalendarLayoutTests: XCTestCase {
    private let monday = CalendarDay("2026-03-02")!

    private func item(_ id: String, _ start: Int, _ end: Int, order: Double? = nil) -> CalendarItem {
        CalendarItem(id: id, title: id, url: "https://example.com/", start: monday.adding(days: start).text,
                     end: monday.adding(days: end).text, color: CalendarPalette.defaults[0].hex, owner: "主责", order: order)
    }

    func testMondayWeekAndFourFiveSixRows() {
        let week = CalendarGridWeek.weeks(containing: monday.adding(days: 6), mode: .week)
        XCTAssertEqual(week.map(\.start), [monday])
        XCTAssertEqual(week[0].cells.map(\.day), (0...6).map { monday.adding(days: $0) })
        XCTAssertFalse(week[0].cells.contains(where: \.isOutsideMonth))
        for (month, expected) in [("2027-02-15", 4), ("2026-02-18", 5), ("2026-03-22", 6)] {
            let day = CalendarDay(month)!
            let weeks = CalendarGridWeek.weeks(containing: day, mode: .month)
            XCTAssertEqual(weeks.count, expected)
            XCTAssertTrue(weeks.allSatisfy { $0.start.isoWeekday == 1 })
            let cells = weeks.flatMap(\.cells)
            XCTAssertEqual(cells.filter { !$0.isOutsideMonth }.count, CalendarDay.daysIn(year: day.year, month: day.month))
            XCTAssertTrue(cells.allSatisfy { $0.isOutsideMonth == ($0.day.month != day.month) })
        }
        XCTAssertEqual(CalendarGridMode.month.step(from: CalendarDay("2026-01-31")!, by: -1).text, "2025-12-01")
        XCTAssertEqual(CalendarGridMode.month.step(from: CalendarDay("2026-12-31")!, by: 1).text, "2027-01-01")
    }

    func testSingleAndCrossWeekSegments() {
        let single = CalendarWeekLayout.layout(weekStart: monday, items: [item("单条", 2, 4)])
        XCTAssertEqual(single.laneCount, 1)
        XCTAssertEqual(single.segments[0].columns, 2...4)
        XCTAssertEqual(single.segments[0].lane, 0)
        XCTAssertFalse(single.segments[0].continuesLeft)
        XCTAssertFalse(single.segments[0].continuesRight)

        let spread = item("跨周", -2, 8)
        let left = CalendarWeekLayout.layout(weekStart: monday.weekStart.adding(days: -7), items: [spread]).segments[0]
        let middle = CalendarWeekLayout.layout(weekStart: monday, items: [spread]).segments[0]
        let right = CalendarWeekLayout.layout(weekStart: monday.adding(days: 7), items: [spread]).segments[0]
        XCTAssertEqual(left.columns, 5...6)
        XCTAssertEqual(middle.columns, 0...6)
        XCTAssertEqual(right.columns, 0...1)
        XCTAssertFalse(left.continuesLeft); XCTAssertTrue(left.continuesRight)
        XCTAssertTrue(middle.continuesLeft); XCTAssertTrue(middle.continuesRight)
        XCTAssertTrue(right.continuesLeft); XCTAssertFalse(right.continuesRight)
    }

    func testGreedyLanesUseOrderAndReuseSpaceOnEitherSide() {
        let input = [item("旧数据", 1, 5), item("中间", 2, 3, order: 3), item("周末", 5, 6, order: 0),
                     item("周初", 0, 1, order: 1), item("重叠", 2, 5, order: 4), item("同权重", 0, 0, order: 4)]
        let result = CalendarWeekLayout.layout(weekStart: monday, items: input)
        XCTAssertEqual(result.segments.map(\.id), [.item("周末"), .item("周初"), .item("中间"), .item("重叠"), .item("同权重"), .item("旧数据")])
        XCTAssertEqual(result.segments.map(\.lane), [0, 0, 0, 1, 1, 2])
        XCTAssertEqual(result.laneCount, 3)
    }

    func testLivePreviewChangesDatesOrderAndBothWeeksWithoutEditingInput() {
        let input = [item("拖拽", 0, 0, order: 8), item("固定", 4, 6, order: 2)]
        let live = CalendarLiveRange(id: "拖拽", range: CalendarDayRange(monday.adding(days: 5), monday.adding(days: 8)), order: 1)
        let first = CalendarWeekLayout.layout(weekStart: monday, items: input, live: live)
        let second = CalendarWeekLayout.layout(weekStart: monday.adding(days: 7), items: input, live: live)
        XCTAssertEqual(first.segments.map(\.id), [.item("拖拽"), .item("固定")])
        XCTAssertEqual(first.segments.map(\.lane), [0, 1])
        XCTAssertEqual(first.segments.first?.columns, 5...6)
        XCTAssertEqual(second.segments.first?.columns, 0...1)
        XCTAssertEqual(second.segments.first?.continuesLeft, true)
        XCTAssertEqual(input[0].start, monday.text)
        XCTAssertEqual(input[0].order, 8)
    }

    func testExternalVisibilityOrderAndOverflowPerDay() {
        func event(_ id: String, _ begin: Int, _ finish: Int, _ time: String, response: String = "", status: String = "confirmed") -> ExternalCalendarEvent {
            ExternalCalendarEvent(id: id, calendarId: "Google", eventId: id, summary: id, isAllDay: false,
                startDate: monday.adding(days: begin).text, endDate: monday.adding(days: finish).text,
                fromTime: time, status: status, responseStatus: response)
        }
        let result = CalendarWeekLayout.layout(weekStart: monday, items: [item("本机", 0, 2)], external: [
            event("晚", 1, 4, "14:00"), event("次日", 2, 2, "09:00"), event("早", 1, 2, "10:00"),
            event("拒绝", 0, 4, "09:00", response: "declined"), event("取消", 0, 4, "09:00", status: "cancelled")
        ])
        XCTAssertEqual(result.segments.map(\.id), [.item("本机"), .external("早"), .external("晚"), .external("次日")])
        XCTAssertEqual(result.segments.map(\.lane), [0, 1, 2, 3])
        let overflow = result.overflow(maxVisibleLanes: 2)
        XCTAssertEqual(overflow.visible.map(\.id), [.item("本机"), .external("早")])
        XCTAssertEqual(overflow.hiddenByColumn, [0, 1, 2, 1, 1, 0, 0])
        XCTAssertEqual(result.overflow(maxVisibleLanes: 0).hiddenByColumn, [1, 3, 4, 1, 1, 0, 0])
    }

    func testDragMathShiftResizeAndEndpointCrossings() {
        let original = CalendarDayRange(monday, monday.adding(days: 3))
        XCTAssertEqual(original.shifted(by: 8), CalendarDayRange(monday.adding(days: 8), monday.adding(days: 11)))
        XCTAssertEqual(original.shifted(by: -1).start, monday.adding(days: -1))
        XCTAssertEqual(original.resizingStart(to: monday.adding(days: 1)).start, monday.adding(days: 1))
        XCTAssertEqual(original.resizingEnd(to: monday.adding(days: 2)).end, monday.adding(days: 2))
        XCTAssertEqual(original.resizingStart(to: monday.adding(days: 5)), CalendarDayRange(monday.adding(days: 3), monday.adding(days: 5)))
        XCTAssertEqual(original.resizingEnd(to: monday.adding(days: -2)), CalendarDayRange(monday.adding(days: -2), monday))
        XCTAssertEqual(CalendarDrag.order(between: 1, and: 5, fallback: nil), 3)
        XCTAssertEqual(CalendarDrag.order(between: nil, and: 1, fallback: nil), 0)
        XCTAssertEqual(CalendarDrag.order(between: 5, and: nil, fallback: nil), 6)
        XCTAssertEqual(CalendarDrag.order(between: nil, and: nil, fallback: 4), 4)
    }

    func testCachedGeometryAndCrossWeekCreation() throws {
        let geometry = CalendarDragGeometry(width: 700, barsTop: 30, laneHeight: 20, rows: [
            .init(weekStart: monday, top: 0, bottom: 100), .init(weekStart: monday.adding(days: 7), top: 100, bottom: 260)
        ])
        let anchor = try XCTUnwrap(geometry.hit(at: CGPoint(x: 600, y: 40)))
        let end = try XCTUnwrap(geometry.hit(at: CGPoint(x: 104, y: 160)))
        XCTAssertEqual(anchor.lane, 0); XCTAssertEqual(end.lane, 1)
        XCTAssertEqual(end.day, monday.adding(days: 8))
        XCTAssertNil(geometry.hit(at: CGPoint(x: 701, y: 70)))
        XCTAssertFalse(CalendarDrag.passedThreshold(from: .zero, to: CGPoint(x: 4, y: -4)))
        XCTAssertTrue(CalendarDrag.passedThreshold(from: .zero, to: CGPoint(x: -5, y: 0)))
        let draft = CalendarDayRange(end.day, anchor.day)
        XCTAssertEqual(draft.start, monday.adding(days: 6))
        let first = CalendarWeekLayout.layout(weekStart: monday, items: [], draft: draft)
        let second = CalendarWeekLayout.layout(weekStart: monday.adding(days: 7), items: [], draft: draft)
        XCTAssertEqual(first.segments.first?.id, .draft)
        XCTAssertEqual(first.segments.first?.continuesRight, true)
        XCTAssertEqual(second.segments.first?.columns, 0...1)
    }

    func testCombinedMoveAndSortingInTargetWeek() throws {
        let geometry = CalendarDragGeometry(width: 700, barsTop: 30, laneHeight: 20, rows: [
            .init(weekStart: monday, top: 0, bottom: 100), .init(weekStart: monday.adding(days: 7), top: 100, bottom: 260)
        ])
        let anchor = try XCTUnwrap(geometry.hit(at: CGPoint(x: 45, y: 34)))
        let target = try XCTUnwrap(geometry.hit(at: CGPoint(x: 243, y: 153)))
        let live = CalendarDrag.adjust(item("拖动", 0, 1, order: 8), operation: .move, anchor: anchor, target: target,
            neighbors: [item("目标上", 9, 9, order: 1), item("目标下", 9, 10, order: 5), item("其它日期", 8, 8, order: 2)])
        XCTAssertEqual(live?.range, CalendarDayRange(monday.adding(days: 9), monday.adding(days: 10)))
        XCTAssertEqual(live?.order, 3)
    }
}
