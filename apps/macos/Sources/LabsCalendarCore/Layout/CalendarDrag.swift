// 移植自 work-flow js/calendar.js：attachDrag 的 cacheGeo、dayAtPoint、orderAtLane 与实时日期覆盖。
import CoreGraphics
import Foundation

public struct CalendarDayRange: Equatable, Sendable {
    public let start: CalendarDay
    public let end: CalendarDay

    public init(_ a: CalendarDay, _ b: CalendarDay) { start = min(a, b); end = max(a, b) }

    public func shifted(by days: Int) -> Self { Self(start.adding(days: days), end.adding(days: days)) }
    public func resizingStart(to day: CalendarDay) -> Self { Self(day, end) }
    public func resizingEnd(to day: CalendarDay) -> Self { Self(start, day) }
}

public struct CalendarDragGeometry: Sendable {
    public struct Row: Sendable {
        public let weekStart: CalendarDay
        public let top: CGFloat
        public let bottom: CGFloat

        public init(weekStart: CalendarDay, top: CGFloat, bottom: CGFloat) {
            self.weekStart = weekStart; self.top = top; self.bottom = bottom
        }
    }

    public struct Hit: Equatable, Sendable {
        public let weekStart: CalendarDay
        public let column: Int
        public let lane: Int
        public var day: CalendarDay { weekStart.adding(days: column) }
    }

    public let width: CGFloat
    public let barsTop: CGFloat
    public let laneHeight: CGFloat
    public let rows: [Row]

    public init(width: CGFloat, barsTop: CGFloat, laneHeight: CGFloat, rows: [Row]) {
        self.width = width; self.barsTop = barsTop; self.laneHeight = laneHeight; self.rows = rows
    }

    public func hit(at point: CGPoint) -> Hit? {
        guard width > 0, laneHeight > 0, point.x >= 0, point.x < width,
              let row = rows.first(where: { point.y >= $0.top && point.y < $0.bottom }) else { return nil }
        let column = min(6, Int(point.x / (width / 7)))
        let lane = max(0, Int(floor((point.y - row.top - barsTop) / laneHeight)))
        return Hit(weekStart: row.weekStart, column: column, lane: lane)
    }
}

public enum CalendarDrag {
    public static func passedThreshold(from start: CGPoint, to end: CGPoint) -> Bool {
        max(abs(start.x - end.x), abs(start.y - end.y)) >= 5
    }

    public static func order(between above: Double?, and below: Double?, fallback: Double?) -> Double? {
        switch (above, below) {
        case let (a?, b?): return a / 2 + b / 2
        case let (a?, nil): return a + 1
        case let (nil, b?): return b - 1
        case (nil, nil): return fallback
        }
    }

    public enum Edge: Sendable { case start, end }
    public enum Operation: Sendable { case move, resize(Edge) }

    /// 指针按下时的命中与源条不变；重排后也按同一日期、泳道坐标换算。
    public static func adjust(_ item: CalendarItem, operation: Operation, anchor: CalendarDragGeometry.Hit,
                              target: CalendarDragGeometry.Hit, neighbors: [CalendarItem]) -> CalendarLiveRange? {
        guard let start = item.startDay, let end = item.endDay, start <= end else { return nil }
        let original = CalendarDayRange(start, end)
        switch operation {
        case .resize(let edge):
            // 保留手柄内的按下偏移：跨周截断端由调用方禁止进入此分支。
            let date = (edge == .start ? start : end).adding(days: target.day.dayIndex - anchor.day.dayIndex)
            return CalendarLiveRange(id: item.id, range: edge == .start ? original.resizingStart(to: date) : original.resizingEnd(to: date), order: item.order)
        case .move:
            let range = original.shifted(by: target.day.dayIndex - anchor.day.dayIndex)
            let weight: Double?
            if target.weekStart == anchor.weekStart, target.lane == anchor.lane { weight = item.order }
            else {
                // 只拿目标周内与移动片段冲突的条作为邻居；互不重叠的条可共享同一泳道。
                let from = max(range.start, target.weekStart)
                let to = min(range.end, target.weekStart.adding(days: 6))
                let sorted = CalendarOrdering.sorted(neighbors.filter { $0.id != item.id && $0.intersects(from, to) })
                let index = min(target.lane, sorted.count)
                let above = index > 0 ? sorted[index - 1].order : nil
                let below = index < sorted.count ? sorted[index].order : nil
                if index == sorted.count, sorted.last?.order == nil, !sorted.isEmpty {
                    // nil 在所有数值之后；保留缺省顺序，避免给数值后反而排到旧条目前面。
                    weight = nil
                } else if index < sorted.count, sorted[index].order == nil, above == nil {
                    weight = (sorted.compactMap(\.order).max() ?? 0) + 1
                } else {
                    weight = order(between: above, and: below, fallback: item.order)
                }
            }
            // save 的 nil 语义为保留旧 order，不能用它清除已存权重。
            return CalendarLiveRange(id: item.id, range: range, order: weight ?? item.order)
        }
    }
}
