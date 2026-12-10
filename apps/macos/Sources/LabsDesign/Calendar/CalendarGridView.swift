// 移植自 work-flow js/calendar.js：周行的绝对坐标条层、clampRows 与展开/收起的遮罩、平移与淡入淡出。
import LabsCalendarCore
import SwiftUI

enum CalendarGridMetrics {
    static let header = Labs.controlHeight
    static let lane = Labs.rowHeight
    static let gutter: CGFloat = 4
    static let handle: CGFloat = 9
    static func visibleLanes(_ mode: CalendarGridMode) -> Int { mode == .week ? 8 : 2 }
    static func height(lanes: Int) -> CGFloat { header + CGFloat(lanes + 1) * lane + gutter }
}

private struct CalendarGridSlot: Identifiable {
    let row: CalendarPageRow
    let top: CGFloat
    let width: CGFloat
    let capacity: Int
    let expanded: Bool
    let heldCapacity: Int?
    var id: CalendarDay { row.id }
    var column: CGFloat { width / 7 }
    var visibleCapacity: Int { expanded ? (heldCapacity ?? max(capacity, row.layout.laneCount)) : capacity }
    var height: CGFloat { CalendarGridMetrics.height(lanes: visibleCapacity) }
    var fullHeight: CGFloat { CalendarGridMetrics.height(lanes: max(visibleCapacity, row.layout.laneCount)) }
    var pinned: CalendarSegment? { row.movingSegment.flatMap { $0.lane >= visibleCapacity ? $0 : nil } }

    var bars: [CalendarSegment] {
        if !expanded { return row.collapsed.visible + (pinned.map { [$0] } ?? []) }
        if heldCapacity == nil { return row.layout.segments }
        // 预览溢出时借用底部留白，不改变按下时的周行高度。
        return row.layout.segments.filter { $0.lane < visibleCapacity } + (pinned.map { [$0] } ?? [])
    }

    func barRect(_ segment: CalendarSegment) -> CGRect {
        let x = CGFloat(segment.columns.lowerBound) * column + (segment.continuesLeft ? 0 : CalendarGridMetrics.gutter)
        let end = CGFloat(segment.columns.upperBound + 1) * column - (segment.continuesRight ? 0 : CalendarGridMetrics.gutter)
        return CGRect(x: x, y: CalendarGridMetrics.header + CGFloat(min(visibleCapacity, segment.lane)) * CalendarGridMetrics.lane,
                      width: max(0, end - x), height: CalendarGridMetrics.lane - CalendarGridMetrics.gutter)
    }

    func overflowRect(_ columnIndex: Int) -> CGRect {
        CGRect(x: CGFloat(columnIndex) * column + CalendarGridMetrics.gutter,
               y: CalendarGridMetrics.header + CGFloat(visibleCapacity) * CalendarGridMetrics.lane,
               width: max(0, column - 2 * CalendarGridMetrics.gutter), height: CalendarGridMetrics.lane - CalendarGridMetrics.gutter)
    }
}

struct CalendarTimeGrid: View {
    @ObservedObject var calendar: CalendarPageModel
    var notify: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Hover?
    @State private var pointerDown = false
    @State private var heldCapacity: Int?
    @State private var width: CGFloat = 0

    private struct Hover: Equatable {
        let week: CalendarDay
        let entry: CalendarEntry.ID
    }
    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day).font(Labs.groupLabel).foregroundStyle(Labs.muted)
                        .frame(maxWidth: .infinity).frame(height: Labs.controlHeight)
                }
            }
            .background(GeometryReader { geometry in
                Labs.clear.onAppear { width = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, value in width = value }
            })
            if width > 0 { grid }
        }
    }

    private var grid: some View {
        let slots = makeSlots()
        let height = slots.last.map { $0.top + $0.height } ?? 0
        let motion = reduceMotion || pointerDown ? nil : LabsMotion.easeOut
        return ZStack(alignment: .topLeading) {
            ForEach(slots) { slot in
                row(slot, animation: motion)
                    .offset(y: slot.top)
                    .animation(motion, value: calendar.expanded)
            }
        }
        // 各行的逻辑高度与滚动范围一次提交；平移、遮罩、溢出条淡入/出负责视觉变化。
        .frame(width: width, height: height, alignment: .topLeading)
        .overlay {
            CalendarPointerSurface(begin: { begin(at: $0, slots: slots) }, hover: { point in
                let result = point.flatMap { point in
                    slot(at: point, in: slots).flatMap { slot in
                        segment(at: point, in: slot).map { Hover(week: slot.id, entry: $0.id) }
                    }
                }
                if result != hovered { hovered = result }
            }).accessibilityHidden(true)
        }
    }

    private func makeSlots() -> [CalendarGridSlot] {
        var top: CGFloat = 0
        return calendar.rows.map { row in
            let slot = CalendarGridSlot(row: row, top: top, width: width,
                capacity: CalendarGridMetrics.visibleLanes(calendar.mode), expanded: calendar.expanded == row.id,
                heldCapacity: heldCapacity)
            top += slot.height
            return slot
        }
    }

    private func row(_ slot: CalendarGridSlot, animation: Animation?) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(slot.row.week.cells) { cell in
                    dateCell(cell, slot: slot)
                }
            }
            moreButtons(slot)
            ForEach(slot.bars) { segment in
                let rect = slot.barRect(segment)
                CalendarTimeBar(segment: segment, member: calendar.activeMember,
                    handles: !pointerDown && hovered == Hover(week: slot.id, entry: segment.id) && canDrag(segment.entry),
                    moving: slot.row.movingSegment?.id == segment.id, action: { calendar.open(segment.entry) })
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: slot.fullHeight, alignment: .topLeading)
        .mask(alignment: .topLeading) { CalendarRowReveal(height: slot.height) }
        .animation(animation, value: slot.expanded)
    }

    private func dateCell(_ cell: CalendarGridWeek.Cell, slot: CalendarGridSlot) -> some View {
        let day = cell.day
        let isToday = day == calendar.today
        let title = day.day == 1 ? "\(day.month)月1日" : String(day.day)
        let background = isToday ? Labs.accentSoft : cell.isOutsideMonth ? Labs.subtle : day.isWeekend ? Labs.wash : Labs.sidebar
        let label = "\(day.text)\(isToday ? "，今天" : "")\(cell.isOutsideMonth ? "，月外" : "")"
        return VStack(alignment: .leading, spacing: 0) {
            if calendar.isMine {
                Button { calendar.newItem(CalendarDayRange(day, day)) } label: {
                    HStack(spacing: 6) {
                        dateLabel(title, today: isToday, outside: cell.isOutsideMonth)
                        Image(systemName: "plus").font(Labs.micro).foregroundStyle(Labs.quiet)
                    }.contentShape(Rectangle())
                }.buttonStyle(LabsTabStyle()).accessibilityLabel("新增排期，\(label)")
            } else {
                dateLabel(title, today: isToday, outside: cell.isOutsideMonth).accessibilityLabel(label)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 9)
        .frame(width: max(0, slot.column - CalendarGridMetrics.gutter), height: slot.fullHeight, alignment: .topLeading)
        .background(background)
        .mask { CalendarRowReveal(height: slot.height - CalendarGridMetrics.gutter, radius: Labs.radiusM) }
        .frame(width: slot.column)
    }

    private func dateLabel(_ title: String, today: Bool, outside: Bool) -> some View {
        Text(title).font(Labs.bodyMedium).monospacedDigit()
            .foregroundStyle(today ? Labs.link : outside ? Labs.quiet : Labs.ink)
            .frame(height: CalendarGridMetrics.header)
    }

    private func moreButtons(_ slot: CalendarGridSlot) -> some View {
        let counts = slot.row.collapsed.hiddenByColumn
        return ForEach(0..<7, id: \.self) { column in
            if slot.expanded ? column == 0 : counts[column] > 0 {
                let rect = slot.overflowRect(column)
                Button { calendar.toggleRow(slot.row) } label: {
                    Text(slot.expanded ? "收起本周" : "+\(counts[column]) 更多").font(Labs.micro).foregroundStyle(Labs.muted)
                        .padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                }.buttonStyle(LabsTabStyle())
                    .accessibilityLabel(slot.expanded ? "收起本周" : "\(slot.id.adding(days: column).text)，还有 \(counts[column]) 条排期，展开本周")
                    .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                    .transition(.opacity)
            }
        }.id(slot.expanded)
    }

    private func canDrag(_ entry: CalendarEntry) -> Bool {
        if case .item(let item) = entry { return calendar.canEdit(item) && !calendar.writing }
        return false
    }

    private func slot(at point: CGPoint, in slots: [CalendarGridSlot]) -> CalendarGridSlot? {
        slots.first { point.y >= $0.top && point.y < $0.top + $0.height }
    }

    private func segment(at point: CGPoint, in slot: CalendarGridSlot) -> CalendarSegment? {
        let local = CGPoint(x: point.x, y: point.y - slot.top)
        guard local.y >= CalendarGridMetrics.header else { return nil }
        let lane = Int((local.y - CalendarGridMetrics.header) / CalendarGridMetrics.lane)
        if let pinned = slot.pinned, slot.barRect(pinned).contains(local) { return pinned }
        guard lane < slot.visibleCapacity else { return nil }
        return slot.row.byLane[lane]?.first { slot.barRect($0).contains(local) }
    }

    private func begin(at point: CGPoint, slots: [CalendarGridSlot]) -> CalendarPointerSurface.Press? {
        guard !calendar.writing, calendar.dialog == nil, let slot = slot(at: point, in: slots) else { return nil }
        let geometry = CalendarDragGeometry(width: width, barsTop: CalendarGridMetrics.header, laneHeight: CalendarGridMetrics.lane,
            rows: slots.map { .init(weekStart: $0.id, top: $0.top, bottom: $0.top + $0.height) })
        guard let anchor = geometry.hit(at: point) else { return nil }
        let local = CGPoint(x: point.x, y: point.y - slot.top)
        let source: CalendarPageModel.DragSource?
        let click: () -> Void
        if let segment = segment(at: point, in: slot) {
            click = { calendar.open(segment.entry) }
            if case .item(let item) = segment.entry, canDrag(segment.entry) {
                let rect = slot.barRect(segment)
                let edge = CalendarGridMetrics.handle
                let operation: CalendarDrag.Operation
                if !segment.continuesLeft, local.x < rect.minX + edge { operation = .resize(.start) }
                else if !segment.continuesRight, local.x >= rect.maxX - edge { operation = .resize(.end) }
                else { operation = .move }
                source = .entry(item, operation)
            } else { source = nil }
        } else if (slot.expanded ? anchor.column == 0 : slot.row.collapsed.hiddenByColumn[anchor.column] > 0),
                  slot.overflowRect(anchor.column).contains(local) {
            source = nil
            click = { calendar.toggleRow(slot.row) }
        } else {
            source = calendar.isMine ? .create : nil
            if local.y < CalendarGridMetrics.header && calendar.isMine {
                click = { calendar.newItem(CalendarDayRange(anchor.day, anchor.day)) }
            } else { click = { calendar.toggleRow(slot.row) } }
        }
        pointerDown = true
        heldCapacity = slots.first(where: \.expanded)?.visibleCapacity
        return CalendarPointerSurface.Press { point in
            if let source, let target = geometry.hit(at: point) {
                calendar.preview(.init(source: source, anchor: anchor, target: target))
            }
        } end: { point, dragged in
            pointerDown = false; heldCapacity = nil
            if !dragged { click(); return }
            guard dragged, let source, let target = geometry.hit(at: point) else { calendar.cancelDrag(); return }
            Task { await calendar.finish(.init(source: source, anchor: anchor, target: target), notify: notify) }
        } cancel: {
            Task { @MainActor in pointerDown = false; heldCapacity = nil; calendar.cancelDrag() }
        }
    }
}

private struct CalendarRowReveal: Shape {
    var height: CGFloat
    var radius: CGFloat = 0
    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let bounds = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, min(height, rect.height)))
        return RoundedRectangle(cornerRadius: radius).path(in: bounds)
    }
}

private struct CalendarTimeBar: View {
    let segment: CalendarSegment
    let member: String
    let handles: Bool
    let moving: Bool
    let action: () -> Void

    var body: some View {
        switch segment.entry {
        case .draft:
            bar(title: "新排期", start: nil, duration: nil, tag: nil, level: nil, color: Labs.link, filled: false)
                .accessibilityHidden(true)
        case .item(let item):
            let time = item.meetingMinutes.map { CalendarVisuals.duration(minutes: $0) }
            Button(action: action) {
                bar(title: item.title, start: nil, duration: time,
                    tag: nil, level: item.effectiveLevel,
                    color: CalendarVisuals.color(item.color), filled: item.type == .design)
            }.buttonStyle(LabsTabStyle())
                .accessibilityLabel("\(item.title)，\(CalendarVisuals.span(item.start, item.end))，\(item.type.label)，优先级 \(item.effectiveLevel.label)，\(item.owner == member ? "主责" : "参与")\(time.map { "，" + $0 } ?? "")")
                .help("\(item.title) · \(item.owner == member ? "主责" : "参与") · \(item.type.label) · \(item.effectiveLevel.label) · \(CalendarVisuals.span(item.start, item.end))\(time.map { " · " + $0 } ?? "")")
        case .external(let event):
            let time = CalendarVisuals.time(event)
            Button(action: action) {
                let sameDay = !event.isAllDay && event.startDate == event.endDate
                bar(title: event.summary, start: event.isAllDay || event.fromTime.isEmpty ? nil : event.fromTime,
                    duration: sameDay ? CalendarVisuals.duration(event.fromTime, event.toTime) : nil,
                    tag: "Google", level: nil, color: Labs.violet, filled: false)
            }.buttonStyle(LabsTabStyle())
                .accessibilityLabel("\(event.summary)，\(CalendarVisuals.span(event.startDate, event.endDate))，\(time)，Google 日程，只读")
                .help("\(event.summary) · \(time) · Google 日程")
        }
    }

    private func bar(title: String, start: String?, duration: String?, tag: String?, level: CalendarItemLevel?,
                     color: Color, filled: Bool) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: segment.continuesLeft ? 0 : Labs.radiusS,
            bottomLeadingRadius: segment.continuesLeft ? 0 : Labs.radiusS,
            bottomTrailingRadius: segment.continuesRight ? 0 : Labs.radiusS,
            topTrailingRadius: segment.continuesRight ? 0 : Labs.radiusS)
        let inset = CalendarGridMetrics.handle
        let foreground = filled ? CalendarVisuals.ink(on: color) : Labs.ink
        // 泳道只有一行高。右侧固定：会议时长 + 优先级椭圆标签；左侧占满剩余宽度：
        // 放得下显示「开始时间 + 标题」，放不下只留标题并截断（开始时间在预览里看）。
        return HStack(spacing: 4) {
            Group {
                if let start {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { barTime(start); barTitle(title, tag: tag) }
                            .fixedSize(horizontal: true, vertical: false)
                        barTitle(title, tag: tag)
                    }
                } else { barTitle(title, tag: tag) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let duration { barTime(duration) }
            // 优先级标签跟随时间条配色：实心条用条上文字色的浅底，描边条用条色作底。
            if let level {
                if filled { CalendarVisuals.levelTag(level, fill: foreground.opacity(0.12), text: foreground) }
                else { CalendarVisuals.levelTag(level, fill: color, text: CalendarVisuals.ink(on: color)) }
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(filled ? color : Labs.paper, in: shape)
        .overlay { shape.strokeBorder(filled && !moving ? Labs.clear : color, lineWidth: moving ? 2 : 1.5) }
        .overlay(alignment: .leading) { if handles && !segment.continuesLeft { handle.padding(.leading, 3) } }
        .overlay(alignment: .trailing) { if handles && !segment.continuesRight { handle.padding(.trailing, 3) } }
        .clipShape(shape).contentShape(shape)
    }

    /// 标签（如 Google）只在和完整标题一起放得下时显示；放不下只留标题并截断。
    private func barTitle(_ title: String, tag: String?) -> some View {
        Group {
            if let tag {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        Text(tag).font(Labs.micro).foregroundStyle(Labs.ink).lineLimit(1)
                            .padding(.horizontal, 3).background(Labs.paper.opacity(0.88), in: RoundedRectangle(cornerRadius: Labs.radiusXS))
                        Text(title).lineLimit(1)
                    }.fixedSize(horizontal: true, vertical: false)
                    Text(title).lineLimit(1)
                }
            } else { Text(title).lineLimit(1) }
        }.font(Labs.caption)
    }

    private func barTime(_ time: String) -> some View {
        Text(time).font(Labs.micro).monospacedDigit().lineLimit(1).fixedSize()
    }

    private var handle: some View {
        Capsule().fill(Labs.muted).frame(width: 2, height: 12).accessibilityHidden(true)
    }
}

