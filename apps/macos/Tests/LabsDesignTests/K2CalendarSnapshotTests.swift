import AppKit
import LabsCalendarCore
import SwiftUI
import XCTest
@testable import LabsDesign

/// 离屏证据只用测试示例和内存存储；不构造生产 CalendarPage 或登录中心。
@MainActor
final class K2CalendarSnapshotTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    func testCalendarSnapshots() async throws {
        let today = CalendarDay("2026-07-15")!
        let owner = "林岚（示例）"
        func item(_ title: String, from: String, to: String, order: Double, color: Int = 0,
                  kind: CalendarItemKind = .design, priority: CalendarItemPriority = .primary, lead: String? = nil,
                  participants: [String]? = nil, level: CalendarItemLevel? = nil) -> CalendarItem {
            CalendarItem(id: title, title: title, url: "https://example.com/design?node-id=1-2",
                description: "此为离屏验收示例。梳理版本边界与交付节奏，确认版式和内容方向后进入下一轮评审。",
                start: "2026-07-" + from, end: "2026-07-" + to, type: kind, priority: priority,
                color: CalendarPalette.defaults[color].hex, fromTime: kind == .meeting ? "14:00" : "",
                toTime: kind == .meeting ? "15:00" : "", owner: lead ?? owner,
                participants: participants ?? ["周宁"], order: order, level: level)
        }
        let records = [
            item("品牌开放日 · 主视觉设计", from: "13", to: "17", order: 1, level: .p0),
            item("周内评审", from: "15", to: "15", order: 2, color: 1, kind: .meeting),
            item("素材归档", from: "14", to: "16", order: 3, color: 2, priority: .secondary),
            item("落地页走查", from: "15", to: "18", order: 4, color: 2, level: .p1),
            item("展示稿交接", from: "16", to: "21", order: 5, color: 1),
            item("专题页版式探索", from: "01", to: "03", order: 6, color: 2),
            item("项目启动会", from: "07", to: "08", order: 7, color: 1, kind: .meeting),
            item("设计系统调整", from: "23", to: "29", order: 8),
            item("案例素材", from: "30", to: "31", order: 9, color: 2, priority: .secondary),
            item("视觉走查 · 参与", from: "14", to: "15", order: 10, color: 1, priority: .secondary,
                 lead: "周宁", participants: [owner, "李可"])
        ]
        let external = ExternalCalendarEvent(id: "test/meeting", calendarId: "test", eventId: "meeting", summary: "跨组协调会",
            description: "离屏验收用的外部会议示例。", location: "线上", isAllDay: false, startDate: "2026-07-16", endDate: "2026-07-17",
            fromTime: "10:30", toTime: "11:00", organizerName: "周宁", attendees: ["林岚", "李可"],
            htmlLink: "https://example.com/calendar", meetingLink: "https://example.com/meeting")
        let model = CalendarPageModel(repository: InMemoryCalendarRepository(items: records), owner: owner,
            today: { today }, externalEvents: { [external] })
        await model.reload(); await model.waitForLayout()
        let app = AppModel()
        app.route = .calendar
        func page() -> some View {
            HStack(spacing: 0) {
                SidebarView()
                Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
                CalendarPageContent(calendar: model)
            }
            .environmentObject(WorkspaceStore(projects: []))
            .environmentObject(app)
        }
        try await render("01-周历", page())
        model.setMode(.month); await model.waitForLayout()
        let row = try XCTUnwrap(model.rows.first { $0.id == today.weekStart })
        XCTAssertTrue(row.layout.overflow(maxVisibleLanes: CalendarGridMetrics.visibleLanes(.month)).hiddenByColumn.contains { $0 > 0 })
        try await render("02-月历", page())
        model.toggleRow(row)
        XCTAssertEqual(model.expanded, row.id)
        try await render("03-月历展开", page())
        try await render("04-编辑排期", modal(above: page()) {
            CalendarEditor(item: records[1], people: model.members, save: { _ in }, delete: { _ in }, close: {})
        })
        try await render("05-排期详情", modal(above: page()) {
            CalendarDetails(entry: .item(records[9]), close: {}, edit: {})
        })
        try await render("06-Google日程详情", modal(above: page()) {
            CalendarDetails(entry: .external(external), close: {})
        })
    }

    private func modal<Background: View, Content: View>(above page: Background, @ViewBuilder content: () -> Content) -> some View {
        page.overlay {
            Labs.black.opacity(0.22)
            content().clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
                .shadow(color: Labs.black.opacity(0.20), radius: 18, y: 8)
        }
    }

    private func render(_ name: String, _ view: some View) async throws {
        let size = CGSize(width: 1280, height: 1024)
        let root = view.environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        XCTAssertEqual(host.bounds.size, size)
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if ProcessInfo.processInfo.environment["LABS_K2_SNAPSHOTS"] == "1" {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: Self.repo.appendingPathComponent("docs/evidence/K2/\(name).png"))
        }
    }
}
