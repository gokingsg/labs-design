import XCTest
@testable import LabsCalendarCore

final class K0ContractTests: XCTestCase {
    func testCalendarDayRoundTripAndWeekday() {
        XCTAssertEqual(CalendarDay("1970-01-01")?.dayIndex, 0)
        XCTAssertEqual(CalendarDay("1970-01-01")?.isoWeekday, 4)
        let day = CalendarDay("2026-12-10")!
        XCTAssertEqual(day.text, "2026-12-10")
        XCTAssertEqual(day.isoWeekday, 4)
        XCTAssertEqual(day.weekStart.text, "2026-12-07")
        XCTAssertEqual(CalendarDay("2026-12-13")!.weekStart.text, "2026-12-07")
        XCTAssertEqual(day.monthStart.text, "2026-12-01")
        XCTAssertEqual(CalendarDay("2024-02-29")?.text, "2024-02-29")
        XCTAssertNil(CalendarDay("2026-02-29"))
        XCTAssertNil(CalendarDay("2026-2-01"))
        XCTAssertNil(CalendarDay("1969-13-01"))
        for index in stride(from: -300_000, to: 2_900_000, by: 997) {
            let value = CalendarDay(dayIndex: index)
            XCTAssertEqual(CalendarDay(value.text)?.dayIndex, index)
        }
    }

    func testJSONMatchesWebKeys() throws {
        let web = """
        {"id":"a1","title":"主视觉","url":"https://www.figma.com/design/x?node-id=1-2","description":"","start":"2026-12-07",
         "end":"2026-12-09","type":"meeting","priority":"secondary","color":"#cce3da","fromTime":"14:00","toTime":"15:00",
         "owner":"林岚","participants":["周宁"],"updatedAt":"2026-12-01T00:00:00.000Z"}
        """
        let item = try JSONDecoder().decode(CalendarItem.self, from: Data(web.utf8))
        XCTAssertEqual(item.type, .meeting)
        XCTAssertEqual(item.priority, .secondary)
        XCTAssertNil(item.order)
        XCTAssertNil(item.level, "网页版没有优先级字段")
        XCTAssertEqual(item.effectiveLevel, .p3, "网页版次排视为 P3")
        let back = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as! [String: Any]
        for key in ["id", "title", "url", "description", "start", "end", "type", "priority", "color", "fromTime", "toTime", "owner", "participants", "updatedAt"] {
            XCTAssertNotNil(back[key], key)
        }
        XCTAssertNil(back["level"], "未设优先级时不写出 level，网页版数据原样保留")
        var leveled = item; leveled.level = .p0
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(leveled)) as! [String: Any]
        XCTAssertEqual(encoded["level"] as? String, "P0")
        XCTAssertEqual(try JSONDecoder().decode(CalendarItem.self, from: JSONEncoder().encode(leveled)).level, .p0)
        XCTAssertEqual(CalendarItem(title: "x", url: "", start: "2026-12-07", end: "2026-12-07", color: "#cce3da", owner: "我").effectiveLevel, .p2)
    }

    func testValidationMirrorsEventPatch() throws {
        let base = CalendarItem(title: "  主视觉  ", url: "https://figma.com/x", start: "2026-12-07", end: "2026-12-08",
                                color: "#CCE3DA", fromTime: "09:00", toTime: "10:00", owner: "伪造",
                                participants: ["林岚", "周宁", "周宁", "我"])
        let ok = try CalendarValidation.normalized(base, owner: "我")
        XCTAssertEqual(ok.title, "主视觉")
        XCTAssertEqual(ok.owner, "我")
        XCTAssertEqual(ok.participants, ["林岚", "周宁"])
        XCTAssertEqual(ok.fromTime, "")
        func fails(_ change: (inout CalendarItem) -> Void, _ message: String) {
            var item = base
            change(&item)
            XCTAssertThrowsError(try CalendarValidation.normalized(item, owner: "我")) {
                XCTAssertEqual(($0 as? CalendarStoreError)?.description, message)
            }
        }
        fails({ $0.end = "2026-12-06" }, "请选择有效的开始与结束日期。")
        fails({ $0.color = "red" }, "请选择有效颜色。")
        fails({ $0.type = .meeting; $0.fromTime = "15:00"; $0.toTime = "14:00" }, "请选择会议时长。")
        fails({ $0.type = .meeting; $0.minutes = 0 }, "请选择会议时长。")
        var legacy = base; legacy.type = .meeting; legacy.fromTime = "14:00"; legacy.toTime = "15:30"
        let converted = try CalendarValidation.normalized(legacy, owner: "我")
        XCTAssertEqual(converted.minutes, 90, "旧数据的起止时间换算成时长")
        XCTAssertEqual(converted.fromTime, ""); XCTAssertEqual(converted.toTime, "", "不记开始时间")
        var timed = base; timed.type = .meeting; timed.minutes = 120
        XCTAssertEqual(try CalendarValidation.normalized(timed, owner: "我").minutes, 120)
        XCTAssertNil(try CalendarValidation.normalized(base, owner: "我").minutes, "设计类没有时长")
        fails({ $0.title = "   " }, "请检查必填字段或内容长度。")
        var noLink = base; noLink.url = "  "
        XCTAssertEqual(try CalendarValidation.normalized(noLink, owner: "我").url, "", "原稿链接选填")
        fails({ $0.url = "file:///etc/hosts" }, "请输入有效的 HTTP 或 HTTPS 链接。")
        fails({ $0.url = "https://u:p@figma.com" }, "请输入有效的 HTTP 或 HTTPS 链接。")
    }

    func testInMemoryRepositoryRules() throws {
        let repo = InMemoryCalendarRepository()
        let fired = Counter()
        let token = repo.observe { fired.add() }
        let a = try repo.save(CalendarItem(title: "A", url: "https://a.com", start: "2026-12-07", end: "2026-12-07", color: "#cce3da", owner: ""), owner: "我")
        let b = try repo.save(CalendarItem(title: "B", url: "https://b.com", start: "2026-12-07", end: "2026-12-07", color: "#cce3da", owner: ""), owner: "我")
        XCTAssertFalse(a.id.isEmpty)
        XCTAssertLessThan(a.order!, b.order!)
        XCTAssertThrowsError(try repo.save(a, owner: "别人")) { XCTAssertEqual($0 as? CalendarStoreError, .notOwner) }
        var stale = a
        _ = try repo.save(a, owner: "我")
        stale.title = "旧"
        XCTAssertThrowsError(try repo.save(stale, owner: "我")) { XCTAssertEqual($0 as? CalendarStoreError, .conflict) }
        _ = try repo.reorder(id: b.id, order: 0.5, owner: "我")
        XCTAssertEqual(try repo.load().map(\.title), ["B", "A"])
        try repo.delete(id: a.id, owner: "我")
        XCTAssertEqual(try repo.load().count, 1)
        XCTAssertEqual(fired.value, 5)
        token.invalidate()
        try repo.delete(id: b.id, owner: "我")
        XCTAssertEqual(fired.value, 5)
    }

    func testOrderingIsStableWithMissingOrder() {
        func item(_ title: String, _ order: Double?) -> CalendarItem {
            CalendarItem(id: title, title: title, url: "https://x.com", start: "2026-12-07", end: "2026-12-07", color: "#cce3da", owner: "我", order: order)
        }
        let sorted = CalendarOrdering.sorted([item("a", nil), item("b", 2), item("c", nil), item("d", 1)])
        XCTAssertEqual(sorted.map(\.title), ["d", "b", "a", "c"])
    }

    func testExternalEventVisibility() {
        var event = ExternalCalendarEvent(id: "p/1", calendarId: "p", eventId: "1", summary: "周会", isAllDay: false,
                                          startDate: "2026-12-07", endDate: "2026-12-07", fromTime: "10:00", toTime: "11:00")
        XCTAssertTrue(event.isVisibleByDefault)
        event.responseStatus = "declined"
        XCTAssertFalse(event.isVisibleByDefault)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
