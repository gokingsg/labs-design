import Foundation
import LabsAlpha
import LabsCalendarCore

struct GoogleSyncWindow: Sendable {
    let days: Range<CalendarDay>
    let from: Date
    let until: Date
    let timeZone: TimeZone

    init(now: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = CalendarDay(date: now, calendar: calendar)
        let midnight = calendar.startOfDay(for: now)
        let sinceMonday = today.isoWeekday - 1
        from = calendar.date(byAdding: .day, value: -sinceMonday - 7, to: midnight) ?? now
        until = calendar.date(byAdding: .day, value: -sinceMonday + 35, to: midnight) ?? now
        days = today.weekStart.adding(days: -7)..<today.weekStart.adding(days: 35)
        self.timeZone = timeZone
    }
}

/// 文件操作、结果解码后的转换和缓存筛选不占用界面线程。
actor GoogleCalendarWorker {
    struct Loaded: Sendable {
        let snapshot: GoogleCalendarCache.Snapshot
        let visible: [ExternalCalendarEvent]
        init(_ snapshot: GoogleCalendarCache.Snapshot) {
            self.snapshot = snapshot; visible = snapshot.visibleEvents
        }
    }

    let client: AlphaGoogleClient
    private let cache: GoogleCalendarCache?

    init(client: AlphaGoogleClient, cache: GoogleCalendarCache?) {
        self.client = client; self.cache = cache
    }

    func load(calendars: [AlphaGoogleCalendar], account: AlphaSession.Snapshot) throws -> Loaded {
        try validate(account)
        var snapshot = matching(try cache?.load() ?? .init(), calendars: calendars)
        snapshot.select(Self.selection(from: calendars, previous: snapshot.calendars))
        return Loaded(snapshot)
    }

    func select(_ selection: [GoogleCalendarCache.Calendar], calendars: [AlphaGoogleCalendar],
                account: AlphaSession.Snapshot) throws -> Loaded {
        try update(calendars: calendars, account: account) { $0.select(selection) }
    }

    func sync(workflowId: String, snapshot: GoogleCalendarCache.Snapshot, calendars: [AlphaGoogleCalendar],
              window: GoogleSyncWindow, timestamp: @Sendable () -> Date, account: AlphaSession.Snapshot) async throws -> Loaded {
        var events: [ExternalCalendarEvent] = []
        for calendar in calendars where snapshot.calendars.contains(where: { $0.id == calendar.id && $0.selected }) {
            let result = try await client.events(workflowId: workflowId, calendar: calendar, from: window.from, until: window.until,
                                                 timeZone: window.timeZone, account: account)
            // 应用同步只接收真实结果；测试回放不能写入生产格式的日程缓存。
            guard !result.mock else { throw AlphaGoogleError.workflowFailed }
            events += try result.events.map(Self.convert)
        }
        return try update(calendars: calendars, account: account) {
            $0.merge(events, calendars: snapshot.calendars, window: window.days, syncedAt: timestamp())
        }
    }

    private func update(calendars: [AlphaGoogleCalendar], account: AlphaSession.Snapshot,
                        change: (inout GoogleCalendarCache.Snapshot) -> Void) throws -> Loaded {
        try validate(account)
        guard let cache else { throw CalendarStoreError.io("无法打开 Google 日历缓存目录。") }
        let updated = try cache.update { state in
            try validate(account)
            state = matching(state, calendars: calendars)
            change(&state)
        }
        return Loaded(updated)
    }

    private func validate(_ account: AlphaSession.Snapshot) throws {
        try Task.checkCancellation()
        guard client.accountSession.isActive(account) else { throw AlphaGoogleError.accountExpired }
    }

    /// 数据格式不增加账号字段。只复用同一个已确认的原始主日历 ID 对应的缓存；`primary` 是别名，不是身份。
    private func matching(_ snapshot: GoogleCalendarCache.Snapshot, calendars: [AlphaGoogleCalendar]) -> GoogleCalendarCache.Snapshot {
        guard let primary = calendars.first(where: \.primary), primary.id != "primary",
              snapshot.calendars.first(where: \.primary)?.id == primary.id else { return .init() }
        return snapshot
    }

    private static func selection(from calendars: [AlphaGoogleCalendar], previous: [GoogleCalendarCache.Calendar]) -> [GoogleCalendarCache.Calendar] {
        calendars.map { calendar in
            .init(id: calendar.id, summary: calendar.summary, primary: calendar.primary,
                  selected: calendar.canReadEvents && (previous.first { $0.id == calendar.id }?.selected ?? (previous.isEmpty && calendar.primary)))
        }
    }

    private static func convert(_ event: AlphaGoogleEvent) throws -> ExternalCalendarEvent {
        guard let start = CalendarDay(event.startDate), let end = CalendarDay(event.endDate), start <= end else {
            throw AlphaGoogleError.invalidResponse
        }
        return .init(id: event.id, calendarId: event.calendarId, eventId: event.eventId, summary: event.summary,
                     description: event.description, location: event.location, isAllDay: event.isAllDay,
                     startDate: event.startDate, endDate: event.endDate, fromTime: event.fromTime, toTime: event.toTime,
                     organizer: event.organizer, organizerName: event.organizerName, attendees: event.attendees.filter { !CalendarVisuals.isResource($0) },
                     status: event.status, responseStatus: event.responseStatus, htmlLink: event.htmlLink,
                     meetingLink: event.meetingLink, updatedAt: event.updatedAt)
    }
}
