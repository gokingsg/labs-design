import AppKit
import LabsCalendarCore
import SwiftUI
import XCTest
@testable import LabsDesign

final class K3WeeklyMeetingSnapshotTests: XCTestCase {
    @MainActor
    func testOffscreenSnapshots() async throws {
        let monday = CalendarDay(year: 2026, month: 12, day: 7)
        try await render(items: Self.samples, week: monday, filename: "周会演示-五条排期.png")
        try await render(items: Self.samples, week: monday.adding(days: 7), filename: "周会演示-空周.png")
    }

    @MainActor
    private func render(items: [CalendarItem], week: CalendarDay, filename: String) async throws {
        _ = NSApplication.shared
        let size = CGSize(width: 1440, height: 900)
        let view = WeeklyMeetingView(model: WeeklyMeetingModel(items: items, week: week), onExit: {})
            .overlay(alignment: .bottomTrailing) {
                Text("离屏快照 · 示例数据").font(Labs.caption).foregroundStyle(Labs.muted)
                    .padding(Labs.radiusL)
            }
            .environment(\.colorScheme, .light)
            .environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.bounds.size, size)

        // 指定像素尺寸，避免 Retina 环境写出 2880×1800。
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                                                  pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                  bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        if let directory = ProcessInfo.processInfo.environment["LABS_K3_EVIDENCE"] {
            try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(filename))
        }
    }

    private static var samples: [CalendarItem] {
        let palette = CalendarPalette.defaults.map(\.hex)
        let url = "https://example.invalid/design?node-id=20-42"
        return [
            CalendarItem(id: "workspace", title: "设计工作台改版", url: url,
                         description: "梳理项目首页、画布和素材库之间的导航路径。补齐多窗口与空状态，统一关联项目、最近打开和失败重试的反馈。周会将逐一对照桌面稿和实际构建，记录本周必须收敛的问题。",
                         start: "2026-12-07", end: "2026-12-10", color: palette[0], owner: "林岚",
                         participants: ["周宁", "顾佳", "许言"], order: 1),
            CalendarItem(id: "system", title: "色彩系统评审", url: url,
                         description: "核对品牌色、暗色模式与正文对比度。",
                         start: "2026-12-08", end: "2026-12-08", type: .meeting, color: palette[2],
                         fromTime: "10:30", toTime: "11:00", owner: "周宁", participants: ["林岚", "徐珊"]),
            CalendarItem(id: "delivery", title: "年会主视觉交付", url: url,
                         description: "交付主视觉横版、邀请函与现场大屏背景。",
                         start: "2026-12-10", end: "2026-12-11", color: palette[1], owner: "顾佳", participants: ["许言"],
                         level: .p0),
            CalendarItem(id: "library", title: "素材库空态", url: url,
                         description: "补齐项目没有素材时的引导和上传反馈。",
                         start: "2026-12-07", end: "2026-12-07", priority: .secondary, color: palette[0], owner: "许言"),
            CalendarItem(id: "a11y", title: "无障碍走查", url: url,
                         description: "一起走查键盘导航和屏幕阅读顺序。",
                         start: "2026-12-11", end: "2026-12-11", type: .meeting, priority: .secondary, color: palette[2],
                         fromTime: "14:00", toTime: "15:00", owner: "徐珊", participants: ["周宁", "林岚"])
        ]
    }
}
