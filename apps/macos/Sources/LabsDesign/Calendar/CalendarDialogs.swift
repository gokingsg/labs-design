import AppKit
import LabsCalendarCore
import SwiftUI

@MainActor
enum CalendarVisuals {
    /// 优先级色块：P0 红、P1 橙、P2 蓝、P3 灰。
    static func levelColor(_ level: CalendarItemLevel) -> Color {
        switch level {
        case .p0: return Labs.error
        case .p1: return Labs.warning
        case .p2: return Labs.link
        case .p3: return Labs.quiet
        }
    }

    /// 椭圆优先级标签，白字实色底，时间条与预览共用。
    static func levelTag(_ level: CalendarItemLevel) -> some View {
        Text(level.label).font(Labs.micro).monospacedDigit().foregroundStyle(Labs.white)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(levelColor(level), in: Capsule())
            .accessibilityLabel("优先级 \(level.label)")
    }

    static func color(_ hex: String) -> Color {
        guard CalendarValidation.isHexColor(hex), let value = UInt32(hex.dropFirst(), radix: 16) else { return Labs.wash }
        return Color(hex: value)
    }

    static func ink(on color: Color) -> Color {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return Labs.ink }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
        return luminance > 0.21 ? Labs.ink : Labs.white
    }

    static func hex(_ color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    static func short(_ day: CalendarDay) -> String { "\(day.month) 月 \(day.day) 日" }
    static func span(_ start: String, _ end: String) -> String { start == end ? start : "\(start) – \(end)" }
    /// Google 会议室等资源日历的地址（如 `…@resource.calendar.google.com`），不是参与的人。
    nonisolated static func isResource(_ address: String) -> Bool {
        address.lowercased().hasSuffix("resource.calendar.google.com")
    }

    /// `HH:mm` → 当天分钟数。
    static func minutes(_ clock: String) -> Int? {
        guard CalendarValidation.isTime(clock) else { return nil }
        let parts = clock.split(separator: ":")
        return Int(parts[0])! * 60 + Int(parts[1])!
    }

    static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    /// 会议时长文案：「1小时」「1.5小时」「45分钟」。起止不合法或不在同一天时为空。
    static func duration(_ from: String, _ to: String) -> String? {
        guard let a = minutes(from), let b = minutes(to), b > a else { return nil }
        let total = b - a
        if total < 60 { return "\(total)分钟" }
        let hours = Double(total) / 60
        let text = hours == hours.rounded() ? String(Int(hours)) : String(format: "%g", (hours * 100).rounded() / 100)
        return text + "小时"
    }

    static func time(_ event: ExternalCalendarEvent) -> String {
        if event.isAllDay { return "全天" }
        if event.fromTime.isEmpty { return event.toTime.isEmpty ? "未提供时间" : event.toTime }
        return event.toTime.isEmpty ? event.fromTime : "\(event.fromTime)–\(event.toTime)"
    }

    static func url(_ value: String) -> URL? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

struct CalendarEditor: View {
    let isNew: Bool
    let people: [String]
    let save: (CalendarItem) async throws -> Void
    let delete: (CalendarItem) async throws -> Void
    let close: () -> Void
    @State private var value: CalendarItem
    @State private var person = ""
    @State private var issue: String?
    @State private var busy = false
    @State private var confirmingDelete = false

    init(item: CalendarItem, people: [String], save: @escaping (CalendarItem) async throws -> Void,
         delete: @escaping (CalendarItem) async throws -> Void, close: @escaping () -> Void) {
        isNew = item.id.isEmpty; self.people = people; self.save = save; self.delete = delete; self.close = close
        _value = State(wrappedValue: item)
    }

    var body: some View {
        VStack(spacing: 0) {
            LabsToolbar(title: isNew ? "新增排期" : "编辑排期", subtitle: "主责 · \(value.owner)") { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        field("项目名称", hint: "必填", text: $value.title, symbol: nil)
                        field("原稿链接", hint: "选填", text: $value.url, symbol: "link")
                    }
                    labeled("项目介绍") {
                        TextEditor(text: $value.description).font(Labs.body).foregroundStyle(Labs.ink)
                            .scrollContentBackground(.hidden).padding(6).frame(height: Labs.controlHeight * 2)
                            .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                            .accessibilityLabel("项目介绍")
                    }
                    HStack(spacing: 12) {
                        CalendarDateEntry(title: "开始日期", text: $value.start)
                        CalendarDateEntry(title: "结束日期", text: $value.end)
                    }
                    HStack(spacing: Labs.gridGap) {
                        labeled("类型") {
                            LabsSegmented(items: CalendarItemKind.allCases, label: \.label, selection: $value.type)
                        }
                        labeled("优先级") {
                            LabsSegmented(items: CalendarItemLevel.allCases, label: \.label,
                                selection: Binding(get: { value.effectiveLevel }, set: { value.level = $0 }))
                        }
                        Spacer(minLength: 0)
                    }
                    .onChange(of: value.type) { _, type in
                        if type == .meeting {
                            if value.fromTime.isEmpty { value.fromTime = "14:00" }
                            if value.toTime.isEmpty { value.toTime = "15:00" }
                        }
                    }
                    if value.type == .meeting {
                        HStack(alignment: .bottom, spacing: 12) {
                            field("开始时间", hint: "14:00", text: $value.fromTime, symbol: "clock")
                            labeled("时长 · \(CalendarVisuals.duration(value.fromTime, value.toTime) ?? "—")") {
                                Slider(value: hours, in: 0.5...maxHours, step: 0.5).tint(Labs.ink)
                                    .frame(height: Labs.controlHeight)
                                    .disabled(CalendarVisuals.minutes(value.fromTime) == nil)
                                    .accessibilityLabel("会议时长")
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        // 改开始时间时保持时长不变，结束时间跟着走。
                        .onChange(of: value.fromTime) { old, new in
                            guard let start = CalendarVisuals.minutes(new) else { return }
                            let kept = CalendarVisuals.minutes(old).flatMap { a in CalendarVisuals.minutes(value.toTime).map { $0 - a } }
                            let length = min(max(kept ?? 60, 30), Int(maxHours * 60))
                            value.toTime = CalendarVisuals.clock(start + length)
                        }
                    }
                    labeled("项目颜色") { palette }
                    participants
                }.padding(Labs.pagePadding)
            }.disabled(busy)
            Divider().overlay(Labs.hairline)
            VStack(alignment: .leading, spacing: 8) {
                if let issue {
                    Text(issue).font(Labs.caption).foregroundStyle(Labs.error).textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    if !isNew {
                        LabsButton(title: "删除", symbol: "trash", kind: .quiet) { confirmingDelete = true }.disabled(busy)
                    }
                    Spacer()
                    LabsButton(title: "取消", action: close).keyboardShortcut(.cancelAction).disabled(busy)
                    LabsButton(title: "保存", kind: .primary) { perform(save) }.disabled(busy)
                }
            }.padding(.horizontal, Labs.pagePadding).padding(.vertical, 12)
        }
        .frame(width: Labs.narrowWidth, height: Labs.sheetHeight)
        .background(Labs.paper)
        .interactiveDismissDisabled(busy)
        .onExitCommand { if !busy { close() } }
        .alert("删除这条排期？", isPresented: $confirmingDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { perform(delete) }
        } message: { Text("参与成员的日历也会一并移除。") }
    }

    private var palette: some View {
        let extra = [("暖砂", Labs.sand), ("浅紫", Labs.violet), ("雾粉", Labs.errorSoft)]
            .compactMap { name, color in CalendarVisuals.hex(color).map { (name: name, hex: $0) } }
        return HStack(spacing: 6) {
            ForEach(CalendarPalette.defaults + extra, id: \.hex) { swatch in
                let selected = swatch.hex.caseInsensitiveCompare(value.color) == .orderedSame
                let color = CalendarVisuals.color(swatch.hex)
                Button { value.color = swatch.hex } label: {
                    Text(swatch.name).font(Labs.caption).foregroundStyle(CalendarVisuals.ink(on: color))
                        .padding(.horizontal, 9).frame(height: Labs.controlHeight)
                        .background(color, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                        .overlay { RoundedRectangle(cornerRadius: Labs.radiusS).strokeBorder(selected ? Labs.link : Labs.clear, lineWidth: 2) }
                }.buttonStyle(LabsTabStyle()).accessibilityAddTraits(selected ? .isSelected : [])
            }
            ColorPicker("自定义颜色", selection: Binding(get: { CalendarVisuals.color(value.color) }, set: {
                if let hex = CalendarVisuals.hex($0) { value.color = hex }
            }), supportsOpacity: false).font(Labs.caption).foregroundStyle(Labs.muted)
        }
    }

    private var name: String {
        let trimmed = person.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.drop(while: { $0 == "@" })).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var participants: some View {
        let suggestions = person.isEmpty ? [] : people.filter { candidate in
            !value.participants.contains(candidate) && (name.isEmpty || candidate.localizedCaseInsensitiveContains(name))
        }
        return labeled("参与成员") {
            HStack(spacing: 8) {
                LabsTextField(placeholder: "成员姓名", text: $person, symbol: "person.badge.plus")
                    .accessibilityLabel("检索或录入参与成员").onSubmit { add(name) }
                LabsButton(title: "添加", symbol: "plus") { add(name) }
                    .disabled(!canAdd(name))
            }
            if !suggestions.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)], alignment: .leading) {
                    ForEach(Array(suggestions.prefix(6)), id: \.self) { candidate in
                        LabsButton(title: candidate, symbol: "plus", kind: .quiet) { add(candidate) }
                            .accessibilityLabel("添加\(candidate)")
                    }
                }
            }
            if !value.participants.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading) {
                    ForEach(value.participants, id: \.self) { member in
                        LabsButton(title: member, symbol: "xmark", kind: .secondary) {
                            value.participants.removeAll { $0 == member }
                        }.accessibilityLabel("移除参与成员\(member)").help(member)
                    }
                }
            }
        }
    }

    private func canAdd(_ candidate: String) -> Bool {
        !candidate.isEmpty && candidate != value.owner && !value.participants.contains(candidate)
    }

    private func add(_ candidate: String) {
        guard canAdd(candidate) else { return }
        value.participants.append(candidate); person = ""
    }

    /// 会议最长 8 小时，且结束不晚于 23:59。
    private var maxHours: Double {
        guard let start = CalendarVisuals.minutes(value.fromTime) else { return 8 }
        return max(0.5, min(8, Double((1439 - start) / 30) / 2))
    }

    /// 滑块按半小时调整，写回结束时间。
    private var hours: Binding<Double> {
        Binding(get: {
            guard let a = CalendarVisuals.minutes(value.fromTime), let b = CalendarVisuals.minutes(value.toTime), b > a
            else { return 1 }
            return min(max(Double(b - a) / 60, 0.5), maxHours)
        }, set: { newValue in
            guard let a = CalendarVisuals.minutes(value.fromTime) else { return }
            value.toTime = CalendarVisuals.clock(a + Int((newValue * 60).rounded()))
        })
    }

    private func field(_ title: String, hint: String, text: Binding<String>, symbol: String?) -> some View {
        labeled(title) { LabsTextField(placeholder: hint, text: text, symbol: symbol).accessibilityLabel(title) }
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            content()
        }
    }

    private func perform(_ operation: @escaping (CalendarItem) async throws -> Void) {
        guard !busy else { return }
        busy = true; issue = nil
        Task {
            defer { busy = false }
            do { try await operation(value); close() }
            catch { issue = CalendarPageModel.message(error) }
        }
    }
}

private struct CalendarDateEntry: View {
    let title: String
    @Binding var text: String
    @State private var selecting = false
    private let calendar = Calendar(identifier: .gregorian)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            HStack(spacing: 6) {
                LabsTextField(placeholder: "YYYY-MM-DD", text: $text, symbol: "calendar")
                    .accessibilityLabel(title).accessibilityHint("四位年、两位月、两位日，用连字符分隔")
                LabsButton(title: "选日期", kind: .secondary) { selecting.toggle() }
                    .accessibilityLabel("选择\(title)")
                    .popover(isPresented: $selecting) {
                        DatePicker(title, selection: date, displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden()
                            .environment(\.calendar, calendar).padding(12)
                    }
            }
        }
    }

    private var date: Binding<Date> {
        Binding(get: {
            guard let day = CalendarDay(text) else { return Date() }
            return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
        }, set: { text = CalendarDay(date: $0, calendar: calendar).text; selecting = false })
    }
}

struct CalendarDetails: View {
    let entry: CalendarEntry
    let close: () -> Void
    var edit: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            LabsToolbar(title: "排期详情", subtitle: edit == nil ? "只读" : nil) { EmptyView() }
            ScrollView {
                LabsPanel {
                    switch entry {
                    case .item(let item): itemDetails(item)
                    case .external(let event): externalDetails(event)
                    case .draft: EmptyView()
                    }
                }.padding(Labs.pagePadding)
            }
            Divider().overlay(Labs.hairline)
            HStack(spacing: 8) {
                Spacer()
                // 底部按钮固定：本人排期「关闭 + 编辑」，只读排期只有「关闭」，Google 日程「关闭 + 打开 Google 日历」。
                // 原稿链接、会议链接放在内容区点击跳转，不随有无链接增减按钮。
                LabsButton(title: "关闭", action: close).keyboardShortcut(.cancelAction)
                if let edit { LabsButton(title: "编辑", symbol: "pencil", kind: .primary, action: edit) }
                if case .external(let event) = entry { open("打开 Google 日历", link: event.htmlLink, primary: true) }
            }.padding(.horizontal, Labs.pagePadding).padding(.vertical, 12)
        }
        .frame(width: Labs.narrowWidth, height: Labs.settingsHeight)
        .background(Labs.paper).onExitCommand(perform: close)
    }

    private func itemDetails(_ item: CalendarItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(item.title, color: CalendarVisuals.color(item.color))
            HStack(spacing: 6) { LabsBadge(text: item.type.label); CalendarVisuals.levelTag(item.effectiveLevel) }
            line("日期", CalendarVisuals.span(item.start, item.end))
            line("时间", item.type == .meeting
                ? "\(item.fromTime)–\(item.toTime)" + (CalendarVisuals.duration(item.fromTime, item.toTime).map { " · " + $0 } ?? "")
                : "全天")
            if let url = CalendarVisuals.url(item.url) { linkLine("原稿链接", url) }
            line("主责", item.owner)
            line("参与成员", item.participants.isEmpty ? "无" : item.participants.joined(separator: "、"))
            line("项目介绍", item.description.isEmpty ? "暂无介绍" : item.description)
        }
    }

    private func externalDetails(_ event: ExternalCalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(event.summary, color: Labs.violet)
            LabsBadge(text: "Google 日程", tone: .accent)
            line("日期", CalendarVisuals.span(event.startDate, event.endDate))
            line("时间", CalendarVisuals.time(event))
            let organizer = event.organizerName.isEmpty ? event.organizer : event.organizerName
            if !organizer.isEmpty { line("组织者", organizer) }
            let people = event.attendees.filter { !CalendarVisuals.isResource($0) }
            if !people.isEmpty { line("参与成员", people.joined(separator: "、")) }
            if !event.location.isEmpty { line("地点", event.location) }
            if let url = CalendarVisuals.url(event.meetingLink) { linkLine("会议链接", url) }
            line("日程介绍", event.description.isEmpty ? "暂无介绍" : event.description)
        }
    }

    private func heading(_ title: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 12, height: 12).accessibilityHidden(true)
            Text(title).font(Labs.pageTitle).foregroundStyle(Labs.ink).textSelection(.enabled)
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(Labs.caption).foregroundStyle(Labs.muted).frame(width: 72, alignment: .leading)
            Text(value).font(Labs.body).foregroundStyle(Labs.ink).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }

    private func linkLine(_ label: String, _ url: URL) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(Labs.caption).foregroundStyle(Labs.muted).frame(width: 72, alignment: .leading)
            Link(destination: url) {
                Text(url.absoluteString).font(Labs.body).foregroundStyle(Labs.link)
                    .lineLimit(1).truncationMode(.middle)
            }.help(url.absoluteString)
        }
    }

    private func open(_ title: String, link: String, primary: Bool = false) -> some View {
        let url = CalendarVisuals.url(link)
        return LabsButton(title: title, symbol: "arrow.up.right", kind: primary ? .primary : .secondary) {
            if let url { NSWorkspace.shared.open(url) }
        }.disabled(url == nil)
    }
}
