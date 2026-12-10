import AppKit
import LabsCalendarCore
import SwiftUI

struct CalendarPage: View {
    var body: some View { LiveCalendarPage() }
}

private struct LiveCalendarPage: View {
    // 账号变化时重建页面模型，不能沿用前一身份的编辑授权或草稿。
    @ObservedObject private var account = AlphaAccountCenter.shared

    var body: some View {
        let owner = CalendarServices.owner
        let repository = CalendarServices.repository
        CalendarPageContent(calendar: CalendarPageModel(repository: repository, owner: owner,
            externalEvents: { CalendarServices.externalEvents() }), present: CalendarServices.presentWeeklyMeeting, google: .shared)
            .id(Identity(owner: owner, repository: repository.map(ObjectIdentifier.init)))
    }

    private struct Identity: Hashable {
        let owner: String
        let repository: ObjectIdentifier?
    }
}

/// 页面内容接受注入模型，以便离屏快照不读取应用的账号和真实存储。
struct CalendarPageContent: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var calendar: CalendarPageModel
    private let present: (([CalendarItem], CalendarDay) -> Void)?
    private let google: GoogleCalendarSync?

    init(calendar: @autoclosure @escaping () -> CalendarPageModel,
         present: (([CalendarItem], CalendarDay) -> Void)? = nil, google: GoogleCalendarSync? = nil) {
        _calendar = StateObject(wrappedValue: calendar())
        self.present = present
        self.google = google
    }

    var body: some View {
        PageContainer {
            LabsToolbar(title: "工作日历", subtitle: "本机排期 · \(calendar.owner)") {
                if let google { GoogleCalendarToolbar(sync: google, refresh: calendar.reloadExternalEvents) }
                LabsButton(title: "周会演示", symbol: "play.rectangle") {
                    present?(calendar.items, calendar.cursor.weekStart)
                }
                .disabled(present == nil || !calendar.loaded)
                .help(present == nil ? "周会演示尚未接入" : "演示所在周的团队排期")
                .accessibilityHint(present == nil ? "周会演示尚未接入" : "演示所在周的团队排期")
                LabsButton(title: "登记外部项目", symbol: "plus", kind: .primary) {
                    calendar.newToday()
                }.disabled(!calendar.hasRepository || calendar.writing)
            }
        } content: {
            if !calendar.hasRepository {
                LabsEmpty(symbol: "calendar", title: "日历存储尚未接入", detail: "存储接入后，此处会显示本机排期。")
            } else if !calendar.loaded, let message = calendar.loadError {
                LabsEmpty(symbol: "calendar.badge.exclamationmark", title: "无法读取排期", detail: message,
                    actionTitle: "重试", action: { Task { await calendar.reload(notify: app.show) } })
            } else if !calendar.loaded {
                ProgressView("正在读取排期").font(Labs.caption).foregroundStyle(Labs.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .task { await calendar.observe(notify: app.show) }
        .sheet(item: $calendar.dialog) { dialog in
            switch dialog {
            case .editor(let item):
                CalendarEditor(item: item, people: calendar.members,
                    save: { try await calendar.save($0, notify: app.show) },
                    delete: { try await calendar.delete($0, notify: app.show) },
                    close: { calendar.dialog = nil })
            case .details(let entry): CalendarDetails(entry: entry) { calendar.dialog = nil }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    heading
                    Spacer(minLength: 8)
                    controls
                }
                VStack(alignment: .leading, spacing: 8) { heading; controls }
            }
            .padding(.horizontal, Labs.pagePadding).padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    CalendarTimeGrid(calendar: calendar, notify: app.show)
                    if calendar.mode == .week, !calendar.isMine { memberLinks }
                    LabsHint(text: calendar.isMine
                        ? "点日期或拖动空白登记排期；拖动时间条改期、排序，拖动两端调整起止日期。"
                        : "成员日历只读。点排期查看详情或打开原稿。")
                }.padding(.horizontal, Labs.pagePadding).padding(.bottom, Labs.pageBottom)
            }
            .defaultScrollAnchor(.top)
        }
        .frame(maxWidth: Labs.contentMaxWidth).frame(maxWidth: .infinity)
    }

    private var heading: some View {
        let week = calendar.cursor.weekStart
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(String(calendar.cursor.year)) 年 \(String(calendar.cursor.month)) 月")
                .font(Labs.pageTitle).foregroundStyle(Labs.ink).accessibilityAddTraits(.isHeader)
            Text(calendar.mode == .week ? "\(CalendarVisuals.short(week)) – \(CalendarVisuals.short(week.adding(days: 6)))" : "月历 · 周一开始")
                .font(Labs.caption).foregroundStyle(Labs.muted)
        }.fixedSize(horizontal: true, vertical: false)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                LabsButton(title: "", symbol: "chevron.left", kind: .icon) { calendar.step(-1) }
                    .accessibilityLabel("上一周期").help("上一周期")
                LabsButton(title: "今天") { calendar.goToToday() }
                LabsButton(title: "", symbol: "chevron.right", kind: .icon) { calendar.step(1) }
                    .accessibilityLabel("下一周期").help("下一周期")
            }
            LabsSegmented(items: CalendarGridMode.allCases, label: { $0 == .week ? "周历" : "月历" },
                selection: Binding(get: { calendar.mode }, set: calendar.setMode))
                .accessibilityLabel("日历视图")
            LabsButton(title: "我的日历", kind: calendar.isMine ? .primary : .secondary) { calendar.selectMember(nil) }
                .accessibilityAddTraits(calendar.isMine ? .isSelected : [])
            if let member = calendar.members.first, calendar.members.count == 1 {
                LabsButton(title: "\(member)的日历", kind: calendar.member == member ? .primary : .secondary) { calendar.selectMember(member) }
                    .accessibilityAddTraits(calendar.member == member ? .isSelected : [])
                    .frame(maxWidth: Labs.searchWidth).help("\(member)的日历")
            } else if !calendar.members.isEmpty {
                Menu {
                    ForEach(calendar.members, id: \.self) { name in
                        Button { calendar.selectMember(name) } label: {
                            if calendar.member == name { Label(name, systemImage: "checkmark") }
                            else { Text(name) }
                        }
                    }
                } label: { Text(calendar.member.map { "\($0)的日历" } ?? "选择成员").lineLimit(1) }
                    .menuStyle(.borderlessButton).font(Labs.bodyMedium)
                    .frame(width: Labs.controlHeight * 4, height: Labs.controlHeight)
                    .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                    .accessibilityLabel("成员日历").accessibilityValue(calendar.member ?? "未选择")
            }
        }.fixedSize(horizontal: true, vertical: false).disabled(calendar.writing)
    }

    private var memberLinks: some View {
        let items = calendar.rows.first?.layout.segments.compactMap { segment -> CalendarItem? in
            if case .item(let item) = segment.entry { return item }
            return nil
        } ?? []
        return VStack(alignment: .leading, spacing: 4) {
            Text("本周项目链接").font(Labs.title).foregroundStyle(Labs.ink)
            if items.isEmpty { Text("本周暂无项目链接。").font(Labs.caption).foregroundStyle(Labs.muted) }
            ForEach(items) { item in
                if let url = CalendarVisuals.url(item.url) {
                    LabsButton(title: item.title, symbol: "arrow.up.right", kind: .quiet) { NSWorkspace.shared.open(url) }
                        .accessibilityLabel("打开原稿，\(item.title)")
                }
            }
        }.padding(.top, 8)
    }
}
