import LabsCalendarCore
import Observation

/// 周会只接收 Labs 排期。直接按闭区间筛选，不按天拆卡。
enum WeeklyMeetingSchedule {
    static func items(_ items: [CalendarItem], for week: CalendarDay) -> [CalendarItem] {
        let monday = week.weekStart
        let sunday = monday.adding(days: 6)
        var seen = Set<String>()
        let entries = items.enumerated().compactMap { index, item -> Entry? in
            guard let start = item.startDay, let end = item.endDay, start <= end,
                  start <= sunday, end >= monday,
                  item.id.isEmpty || seen.insert(item.id).inserted else { return nil }
            return Entry(index: index, item: item, start: start)
        }
        return entries.sorted { lhs, rhs in
            if lhs.item.effectiveLevel != rhs.item.effectiveLevel { return lhs.item.effectiveLevel < rhs.item.effectiveLevel }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            // 与 CalendarOrdering 一致：有权重的优先；没有权重的保留原相对顺序。
            switch (lhs.order, rhs.order) {
            case let (a?, b?) where a != b: return a < b
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return lhs.index < rhs.index
            default: break
            }
            if lhs.item.title != rhs.item.title { return lhs.item.title < rhs.item.title }
            return lhs.index < rhs.index
        }.map(\.item)
    }

    private struct Entry {
        let index: Int
        let item: CalendarItem
        let start: CalendarDay
        var order: Double? { item.order.flatMap { $0.isFinite ? $0 : nil } }
    }

    static func dateRange(from start: CalendarDay, through end: CalendarDay) -> String {
        func label(_ day: CalendarDay, withYear: Bool) -> String {
            let date = day.components
            return (withYear ? "\(date.year) 年 " : "") + "\(date.month) 月 \(date.day) 日"
        }
        let crossesYear = start.year != end.year
        let first = label(start, withYear: crossesYear)
        return start == end ? first : "\(first) — \(label(end, withYear: crossesYear))"
    }
}

@MainActor @Observable
final class WeeklyMeetingModel {
    private var allItems: [CalendarItem]
    private(set) var week: CalendarDay

    init(items: [CalendarItem], week: CalendarDay) {
        allItems = items
        self.week = week.weekStart
    }

    var items: [CalendarItem] { WeeklyMeetingSchedule.items(allItems, for: week) }

    func replace(items: [CalendarItem], week: CalendarDay) {
        allItems = items
        self.week = week.weekStart
    }

    func step(weeks: Int) { week = week.adding(days: weeks * 7) }
}
