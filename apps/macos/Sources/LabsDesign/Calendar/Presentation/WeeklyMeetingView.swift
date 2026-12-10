import AppKit
import LabsCalendarCore
import SwiftUI

/// 独立投屏窗口，不改变工作日历的导航或选中状态。
struct WeeklyMeetingView: View {
    let model: WeeklyMeetingModel
    let onExit: () -> Void

    /// 版式按 1440 宽设计。更宽的投屏把整页等比放大（最多 2 倍），字号、间距仍全部来自 Labs 令牌。
    static let designWidth: CGFloat = 1440

    static func scale(for width: CGFloat) -> CGFloat { min(max(width / designWidth, 1), 2) }

    var body: some View {
        GeometryReader { proxy in
            let scale = Self.scale(for: proxy.size.width)
            content
                .frame(width: proxy.size.width / scale, height: proxy.size.height / scale)
                .scaleEffect(scale, anchor: .topLeading)
        }
        .background(Labs.sidebar.ignoresSafeArea())
    }

    private var content: some View {
        let items = model.items
        return VStack(spacing: 0) {
            header(count: items.count)
            if items.isEmpty {
                VStack(spacing: Labs.radiusL) {
                    Image(systemName: "calendar").font(Labs.font(36, .light)).foregroundStyle(Labs.quiet)
                        .accessibilityHidden(true)
                    Text("本周没有排期").font(Labs.font(24, .medium)).foregroundStyle(Labs.ink)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Labs.radiusL) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            WeeklyMeetingCard(item: item)
                        }
                    }
                    .padding(.horizontal, Labs.pagePadding)
                    .padding(.top, Labs.radiusL)
                    .padding(.bottom, Labs.pageBottom)
                }
                .id(model.week)
            }
        }
        .background(Labs.sidebar.ignoresSafeArea())
    }

    private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            HStack(spacing: Labs.radiusM) {
                Text("工作日历 / 周会演示").font(Labs.font(16, .medium)).foregroundStyle(Labs.muted)
                Spacer()
                LabsButton(title: "上一周", symbol: "chevron.left") { model.step(weeks: -1) }
                    .help("向左方向键")
                LabsButton(title: "下一周", symbol: "chevron.right") { model.step(weeks: 1) }
                    .help("向右方向键")
                LabsButton(title: "退出演示", symbol: "xmark", action: onExit)
                    .help("Esc")
            }
            HStack(alignment: .firstTextBaseline, spacing: Labs.gridGap) {
                Text(WeeklyMeetingSchedule.dateRange(from: model.week, through: model.week.adding(days: 6)))
                    .font(Labs.font(36, .semibold)).foregroundStyle(Labs.ink).accessibilityAddTraits(.isHeader)
                Text("\(count) 条排期").font(Labs.font(16)).foregroundStyle(Labs.muted)
            }
        }
        .padding(.horizontal, Labs.pagePadding)
        .padding(.vertical, Labs.gridGap)
        .background(Labs.paper)
        .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
    }
}

private struct WeeklyMeetingCard: View {
    let item: CalendarItem

    var body: some View {
        LabsPanel(padding: Labs.nodeInset) {
            HStack(alignment: .center, spacing: Labs.gridGap) {
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(item.title).font(Labs.font(22, .semibold)).foregroundStyle(Labs.ink)
                        .accessibilityAddTraits(.isHeader)
                    if !item.description.isEmpty { detail(item.description) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    HStack(spacing: 8) {
                        Text(item.type.label).font(Labs.font(16, .semibold)).foregroundStyle(Labs.ink)
                        CalendarVisuals.levelTag(item.effectiveLevel)
                    }
                    if let start = item.startDay, let end = item.endDay {
                        detail(WeeklyMeetingSchedule.dateRange(from: start, through: end))
                    }
                    if item.type == .meeting {
                        detail("\(item.fromTime)–\(item.toTime)"
                               + (CalendarVisuals.duration(item.fromTime, item.toTime).map { " · " + $0 } ?? "")).monospacedDigit()
                    }
                }
                .frame(width: Labs.searchWidth, alignment: .leading)

                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    detail("主责：\(item.owner)")
                    detail("参与：\(item.participants.isEmpty ? "无" : item.participants.joined(separator: "、"))")
                }
                .frame(width: Labs.searchWidth, alignment: .leading)

                if let url = originalURL {
                    LabsButton(title: "打开原稿", symbol: "arrow.up.right") { NSWorkspace.shared.open(url) }
                        .fixedSize()
                        .accessibilityLabel("打开原稿：\(item.title)")
                }
            }
            .padding(.leading, Labs.radiusM)
        }
        .overlay(alignment: .leading) {
            Capsule().fill(projectColor).frame(width: Labs.radiusXS).padding(.vertical, Labs.radiusM)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(Labs.font(16)).foregroundStyle(Labs.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var projectColor: Color {
        guard CalendarValidation.isHexColor(item.color), let hex = UInt32(item.color.dropFirst(), radix: 16)
        else { return Labs.active }
        return Color(hex: hex)
    }

    private var originalURL: URL? {
        guard let url = URL(string: item.url), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}
