// 移植自 work-flow js/calendar.js：renderWeekRow / layoutWeek / clampRows。
import Foundation

public enum CalendarGridMode: CaseIterable, Sendable {
    case week, month

    public func step(from day: CalendarDay, by direction: Int) -> CalendarDay {
        if self == .week { return day.adding(days: 7 * direction) }
        // CalendarDay 支持以月首为基准跨月；这里先归一化月份。
        let month = day.month - 1 + direction
        let normalized = ((month % 12) + 12) % 12
        return CalendarDay(year: day.year + (month - normalized) / 12, month: normalized + 1, day: 1)
    }
}

public struct CalendarGridWeek: Identifiable, Equatable, Sendable {
    public struct Cell: Identifiable, Equatable, Sendable {
        public let day: CalendarDay
        public let isOutsideMonth: Bool
        public var id: CalendarDay { day }
    }

    public let start: CalendarDay
    public let cells: [Cell]
    public var id: CalendarDay { start }
    public var end: CalendarDay { start.adding(days: 6) }

    public static func weeks(containing cursor: CalendarDay, mode: CalendarGridMode) -> [Self] {
        let first = mode == .week ? cursor.weekStart : cursor.monthStart.weekStart
        let last = mode == .week ? first : CalendarDay(year: cursor.year, month: cursor.month,
            day: CalendarDay.daysIn(year: cursor.year, month: cursor.month)).weekStart
        return stride(from: first.dayIndex, through: last.dayIndex, by: 7).map { index in
            let start = CalendarDay(dayIndex: index)
            return Self(start: start, cells: (0..<7).map { column in
                let day = start.adding(days: column)
                return Cell(day: day, isOutsideMonth: mode == .month && day.month != cursor.month)
            })
        }
    }
}

public enum CalendarEntry: Identifiable, Equatable, Sendable {
    public enum ID: Hashable, Sendable { case item(String), external(String), draft }
    case item(CalendarItem)
    case external(ExternalCalendarEvent)
    case draft(CalendarDayRange)

    public var id: ID {
        switch self {
        case .item(let item): return .item(item.id)
        case .external(let event): return .external(event.id)
        case .draft: return .draft
        }
    }
}

public struct CalendarLiveRange: Equatable, Sendable {
    public let id: String
    public let range: CalendarDayRange
    public let order: Double?

    public init(id: String, range: CalendarDayRange, order: Double?) {
        self.id = id; self.range = range; self.order = order
    }
}

public struct CalendarSegment: Identifiable, Equatable, Sendable {
    public let entry: CalendarEntry
    public let columns: ClosedRange<Int>
    public let lane: Int
    public let continuesLeft: Bool
    public let continuesRight: Bool
    public var id: CalendarEntry.ID { entry.id }
}

public struct CalendarWeekLayout: Equatable, Sendable {
    public let segments: [CalendarSegment]
    public let laneCount: Int

    public struct Overflow: Equatable, Sendable {
        public let visible: [CalendarSegment]
        public let hiddenByColumn: [Int]
    }

    public func overflow(maxVisibleLanes: Int) -> Overflow {
        var visible: [CalendarSegment] = []
        var counts = Array(repeating: 0, count: 7)
        for segment in segments {
            if segment.lane < maxVisibleLanes { visible.append(segment) }
            else { for column in segment.columns { counts[column] += 1 } }
        }
        return Overflow(visible: visible, hiddenByColumn: counts)
    }

    public static func layout(weekStart: CalendarDay, items: [CalendarItem], external: [ExternalCalendarEvent] = [],
                              live: CalendarLiveRange? = nil, draft: CalendarDayRange? = nil) -> Self {
        let weekEnd = weekStart.adding(days: 6)
        var occupied: [UInt8] = []
        var segments: [CalendarSegment] = []
        func place(_ entry: CalendarEntry, start: CalendarDay?, end: CalendarDay?) {
            guard let start, let end, start <= end, start <= weekEnd, end >= weekStart else { return }
            let first = max(start.dayIndex - weekStart.dayIndex, 0)
            let last = min(end.dayIndex - weekStart.dayIndex, 6)
            let columns = first...last
            // 一个泳道是七位占用图。按 order 而非按时间遍历，须同时检查片段左侧和右侧的空位。
            let bits = UInt8(((1 << columns.count) - 1) << first)
            let lane = occupied.firstIndex { $0 & bits == 0 } ?? occupied.count
            if lane == occupied.count { occupied.append(bits) } else { occupied[lane] |= bits }
            segments.append(CalendarSegment(entry: entry, columns: columns, lane: lane,
                continuesLeft: start < weekStart, continuesRight: end > weekEnd))
        }

        let local = items.compactMap { item -> CalendarItem? in
            if let live, live.id == item.id {
                guard live.range.start <= weekEnd, live.range.end >= weekStart else { return nil }
                var moved = item
                moved.start = live.range.start.text; moved.end = live.range.end.text; moved.order = live.order
                return moved
            }
            return item.intersects(weekStart, weekEnd) ? item : nil
        }
        for item in CalendarOrdering.sorted(local) { place(.item(item), start: item.startDay, end: item.endDay) }
        // 草稿不占用任何持久化 ID，位置在本机排期之后、只读日程之前。
        if let draft { place(.draft(draft), start: draft.start, end: draft.end) }
        let visibleExternal = external.filter { event in
            guard event.isVisibleByDefault, let start = event.startDay, let end = event.endDay else { return false }
            return start <= weekEnd && end >= weekStart
        }.sorted { ($0.startDate, $0.fromTime, $0.id) < ($1.startDate, $1.fromTime, $1.id) }
        // 外部日程不会占用本机排期的泳道，即使两段日期不重叠；外部日程之间仍可复用空位。
        if !visibleExternal.isEmpty {
            for lane in occupied.indices { occupied[lane] = 0b111_1111 }
        }
        for event in visibleExternal {
            place(.external(event), start: event.startDay, end: event.endDay)
        }
        return Self(segments: segments, laneCount: occupied.count)
    }
}
