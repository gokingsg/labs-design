import Foundation
import LabsCalendarCore
import XCTest

final class K4GoogleCacheTests: XCTestCase {
    func testReadWriteAndCorruptRebuild() throws {
        let package = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let root = package.appendingPathComponent(".build/k4-tmp/\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = GoogleCalendarCache(root: root)
        XCTAssertEqual(try cache.load(), .init())
        let expected = try cache.update {
            $0 = .init(syncedAt: "2026-12-10T00:00:00.000Z", calendars: [selection("main")], events: [event("holiday")])
        }
        XCTAssertEqual(try cache.load(), expected)
        let file = root.appendingPathComponent("calendar/google-cache.json")
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        try Data("损坏的缓存".utf8).write(to: file)
        XCTAssertEqual(try cache.load(), .init())
        try cache.update { $0 = expected }
        XCTAssertEqual(try cache.load(), expected)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)),
                       [".lock", "google-cache.json"])
    }

    func testMergeReplacesOnlyOverlappingSelectedEventsAndPrunesDeselectedCalendar() {
        let window = CalendarDay("2026-12-07")!..<CalendarDay("2026-12-21")!
        var snapshot = GoogleCalendarCache.Snapshot(calendars: [selection("main"), selection("shared")], events: [
            event("before", start: "2026-12-01"), event("upper", start: "2026-12-21"), event("after", start: "2026-12-22"),
            event("crosses-lower", start: "2026-12-06", end: "2026-12-07"), event("gone"), event("moved", start: "2026-12-01"),
            event("obsolete", calendar: "shared", start: "2026-12-22")
        ])
        snapshot.merge([event("new"), event("moved"), event("declined", response: "declined"), event("bad-calendar", calendar: "shared")],
                       calendars: [selection("main"), selection("shared", selected: false)], window: window, syncedAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(snapshot.syncedAt, "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(snapshot.events.map(\.eventId), ["before", "declined", "moved", "new", "upper", "after"])
        XCTAssertEqual(snapshot.visibleEvents.map(\.eventId), ["before", "moved", "new", "upper", "after"])
    }

    private func selection(_ id: String, selected: Bool = true) -> GoogleCalendarCache.Calendar {
        .init(id: id, summary: id, primary: id == "main", selected: selected)
    }

    private func event(_ id: String, calendar: String = "main", start: String = "2026-12-10", end: String? = nil,
                       response: String = "") -> ExternalCalendarEvent {
        .init(id: "\(calendar)/\(id)", calendarId: calendar, eventId: id, summary: "示例", isAllDay: true,
              startDate: start, endDate: end ?? start, responseStatus: response)
    }
}
