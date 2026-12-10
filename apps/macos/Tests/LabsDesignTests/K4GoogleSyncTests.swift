import AppKit
import LabsAlpha
import LabsCalendarCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class K4GoogleSyncTests: XCTestCase {
    private static let package = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private static let now = ISO8601DateFormatter().date(from: "2026-12-10T04:30:00Z")!
    private static let zone = TimeZone(identifier: "Asia/Singapore")!

    func testConsentThenApproveRerunRefreshesOpenCalendarAndSanitizesCache() async throws {
        let fixture = try make()
        let sync = fixture.sync
        let previous = CalendarServices.externalEvents
        sync.bindExternalEvents()
        defer { CalendarServices.externalEvents = previous }
        let page = CalendarPageModel(repository: InMemoryCalendarRepository(), owner: "示例用户",
            today: { CalendarDay("2026-12-10")! }, externalEvents: { CalendarServices.externalEvents() })
        await page.reload(); await page.waitForLayout()
        XCTAssertTrue(page.rows.flatMap(\.layout.segments).isEmpty)

        fixture.server.nextRun = .consent
        sync.syncNow(); await sync.waitForOperation()
        XCTAssertEqual(sync.status, .consentRequired)
        XCTAssertEqual(fixture.server.postedConsents, [])
        XCTAssertEqual(fixture.server.runCount, 1)
        XCTAssertEqual(sync.selected, ["owner@example.test"])
        XCTAssertTrue(sync.visibleEvents.isEmpty)
        if capture { try await render("03-待同意", demo { GoogleCalendarPanel(sync: sync) }, size: CGSize(width: 460, height: 480)) }

        sync.allowConsent(); await sync.waitForOperation()
        XCTAssertEqual(sync.status, .synced("12:30"))
        XCTAssertEqual(fixture.server.postedConsents, [42])
        XCTAssertEqual(fixture.server.postedAutoApprove, [true], "默认按 Alpha 网站的「以后自动允许」提交")
        XCTAssertEqual(fixture.server.runCount, 2)
        XCTAssertEqual(CalendarServices.externalEvents().map(\.id), ["owner@example.test/review"])
        page.reloadExternalEvents(); await page.waitForLayout()
        let meeting = try XCTUnwrap(page.rows.flatMap(\.layout.segments).first)
        guard case .external = meeting.entry else { return XCTFail("导入的日程应使用外部只读会议条") }
        page.open(meeting.entry)
        guard case .details(.external) = page.dialog else { return XCTFail("Google 日程不能进入编辑器") }
        page.dialog = nil

        let cache = try String(contentsOf: fixture.root.appendingPathComponent("calendar/google-cache.json"), encoding: .utf8)
        XCTAssertFalse(cache.contains("ya29."))
        XCTAssertFalse(cache.contains("test-session"))
        XCTAssertFalse(cache.contains("access_token"))
        XCTAssertFalse(String(reflecting: sync.visibleEvents).contains("ya29."))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("canvas/jobs.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("calendar/events.json").path))

        if capture {
            let app = AppModel(); app.route = .calendar
            try await render("01-周历", demo {
                CalendarPageContent(calendar: page, google: sync).environmentObject(app)
            }, size: CGSize(width: 1120, height: 660))
            try await render("02-日历选择", demo { GoogleCalendarPanel(sync: sync) }, size: CGSize(width: 460, height: 480))
            try await render("04-设置账号", demo {
                GoogleCalendarSection(sync: sync).padding(Labs.pagePadding)
            }, size: CGSize(width: 570, height: 270))
        }

        sync.setSelected("busy", true); await sync.waitForOperation()
        XCTAssertFalse(sync.selected.contains("busy"))
        sync.setSelected("owner@example.test", false); await sync.waitForOperation()
        XCTAssertTrue(sync.selected.isEmpty)
        XCTAssertTrue(sync.visibleEvents.isEmpty)
        XCTAssertEqual(try GoogleCalendarCache(root: fixture.root).load().events, [])
        page.reloadExternalEvents(); await page.waitForLayout()
        XCTAssertTrue(page.rows.flatMap(\.layout.segments).isEmpty)
    }

    func testSecondarySelectionPersistsAndImportsOnNextSync() async throws {
        let fixture = try make()
        let sync = fixture.sync
        sync.syncNow(); await sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 1)
        sync.setSelected("shared", true); await sync.waitForOperation()
        XCTAssertEqual(sync.selected, ["owner@example.test", "shared"])
        XCTAssertEqual(fixture.server.runCount, 1)
        sync.syncNow(); await sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 3)
        XCTAssertEqual(fixture.server.calendarInputs, ["primary", "primary", "shared"])
        XCTAssertEqual(Set(sync.visibleEvents.map(\.id)), ["owner@example.test/review", "shared/review"])
        let cache = GoogleCalendarCache(root: fixture.root)
        XCTAssertEqual(try cache.load().calendars.filter(\.selected).count, 2)
    }

    func testRefusalDoesNotApproveOrAutomaticallyRerun() async throws {
        let fixture = try make()
        fixture.server.nextRun = .consent
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .consentRequired)
        fixture.sync.cancelConsent()
        fixture.sync.calendarAppeared()
        fixture.sync.allowConsent()
        await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .consentCancelled)
        XCTAssertEqual(fixture.server.postedConsents, [])
        XCTAssertEqual(fixture.server.runCount, 1)
    }

    func testAuthInitRoutesToExplicitBrowserAuthorization() async throws {
        let fixture = try make()
        fixture.server.nextRun = .authInit
        fixture.sync.calendarAppeared(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .missingScopes)
        XCTAssertEqual(fixture.browser.urls, [])
        fixture.server.nextRun = .completed
        fixture.sync.connect(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.browser.urls.map(\.path), ["/userauth/launch"])
        XCTAssertEqual(fixture.sync.status, .synced("12:30"))
        XCTAssertEqual(fixture.server.postedConsents, [])
        XCTAssertEqual(fixture.server.runCount, 2)
    }

    func testSignedOutUnconfiguredDisconnectedMissingScopesAndExpiry() async throws {
        let account = AlphaSession()
        let signedOut = try make(account: account)
        signedOut.sync.syncNow(); await signedOut.sync.waitForOperation()
        XCTAssertEqual(signedOut.sync.status, .signedOut)
        XCTAssertEqual(signedOut.server.runCount, 0)

        let unconfigured = try make(workflow: nil)
        unconfigured.sync.syncNow(); await unconfigured.sync.waitForOperation()
        XCTAssertEqual(unconfigured.sync.status, .unconfigured)
        XCTAssertEqual(unconfigured.server.runCount, 0)
        let fixture = try make()
        fixture.server.connection = .disconnected
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .disconnected)
        fixture.server.connection = .partial
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .missingScopes)
        fixture.server.connection = .expired
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .signedOut)
        XCTAssertFalse(fixture.account.signedIn)
    }

    func testAppearanceThrottleAndWindowAcrossDST() async throws {
        let clock = K4Clock(Self.now)
        let fixture = try make(now: { clock.date })
        fixture.sync.calendarAppeared(); await fixture.sync.waitForOperation()
        clock.advance(299)
        fixture.sync.calendarAppeared(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 1)
        clock.advance(1)
        fixture.sync.calendarAppeared(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 2)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 2)
        clock.advance(15 * 60)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.server.runCount, 3)

        let march = ISO8601DateFormatter().date(from: "2026-03-04T22:00:00Z")!
        let zone = TimeZone(identifier: "America/New_York")!
        let window = GoogleSyncWindow(now: march, timeZone: zone)
        let formatter = ISO8601DateFormatter(); formatter.timeZone = zone
        XCTAssertEqual(formatter.string(from: window.from), "2026-02-23T00:00:00-05:00")
        XCTAssertEqual(formatter.string(from: window.until), "2026-04-06T00:00:00-04:00")
    }

    func testForeignPrimaryCacheIsNotExposedDuringConsent() async throws {
        let fixture = try make()
        try GoogleCalendarCache(root: fixture.root).update {
            $0 = .init(calendars: [.init(id: "someone-else@example.test", summary: "旧账号", primary: true, selected: true),
                                    .init(id: "shared", summary: "共享", primary: false, selected: true)], events: [
                .init(id: "shared/old", calendarId: "shared", eventId: "old", summary: "旧会议", isAllDay: true,
                      startDate: "2026-12-10", endDate: "2026-12-10")
            ])
        }
        fixture.server.nextRun = .consent
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.status, .consentRequired)
        XCTAssertEqual(fixture.sync.selected, ["owner@example.test"])
        XCTAssertTrue(fixture.sync.visibleEvents.isEmpty)
    }

    private func make(account: AlphaSession = AlphaSession(session: "test-session"), workflow: String? = "31291",
                      now: (@Sendable () -> Date)? = nil) throws -> Fixture {
        let root = Self.package.appendingPathComponent(".build/k4-tmp/\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let server = K4GoogleStub.Server()
        K4GoogleStub.install(server)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [K4GoogleStub.self]
        let client = AlphaGoogleClient(accountSession: account, base: URL(string: "https://k4.invalid")!,
                                       session: URLSession(configuration: config))
        let browser = Browser()
        let fixed = Self.now
        let sync = GoogleCalendarSync(client: client, cache: GoogleCalendarCache(root: root), workflowId: { workflow },
            openBrowser: { browser.urls.append($0); return true }, now: now ?? { fixed }, timeZone: { Self.zone },
            pollInterval: .milliseconds(1), pollTimeout: .seconds(2))
        return Fixture(root: root, sync: sync, account: account, browser: browser, server: server)
    }

    private struct Fixture {
        let root: URL
        let sync: GoogleCalendarSync
        let account: AlphaSession
        let browser: Browser
        let server: K4GoogleStub.Server
    }
    private final class Browser { var urls: [URL] = [] }

    private var capture: Bool { ProcessInfo.processInfo.environment["LABS_K4_SNAPSHOTS"] == "1" }

    private func demo<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Text("离线验收 · 示例数据").font(Labs.caption).foregroundStyle(Labs.muted)
                .padding(.vertical, Labs.radiusM)
            content()
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Labs.paper)
    }

    private func render(_ name: String, _ view: some View, size: CGSize) async throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN")))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let output = Self.package.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/evidence/K4/\(name).png")
        try await Task.detached { try png.write(to: output) }.value
    }
}

private final class K4Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    var date: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value.addTimeInterval(seconds) } }
}

@MainActor
extension K4GoogleSyncTests {

    /// 生产实测（2026-12-10）：同意只放行等待中的那次运行；不带 autoApprove 时，下一次运行仍会要求同意。
    func testConsentNotRememberedAsksAgainAndRememberedRunsContinueThroughNotice() async throws {
        let fixture = try make()
        let sync = fixture.sync
        fixture.server.nextRun = .consent
        sync.syncNow(); await sync.waitForOperation()
        XCTAssertEqual(sync.status, .consentRequired)

        sync.rememberConsent = false
        sync.allowConsent(); await sync.waitForOperation()
        XCTAssertEqual(fixture.server.postedAutoApprove, [false])
        XCTAssertEqual(sync.status, .consentRequired, "不记住时重跑会再次要求同意")

        sync.rememberConsent = true
        sync.allowConsent(); await sync.waitForOperation()
        XCTAssertEqual(fixture.server.postedAutoApprove, [false, true])
        XCTAssertEqual(sync.status, .synced("12:30"), "auth.consent 通知不能中断运行")

        sync.syncNow(); await sync.waitForOperation()
        XCTAssertEqual(sync.status, .synced("12:30"))
        XCTAssertEqual(fixture.server.postedConsents.count, 2, "记住后不再提交同意")
        XCTAssertEqual(sync.calendars.map(\.id), ["owner@example.test", "shared", "busy"])
    }

    func testMeetingRoomResourcesAreNotImportedAsAttendees() async throws {
        let fixture = try make()
        fixture.sync.syncNow(); await fixture.sync.waitForOperation()
        XCTAssertEqual(fixture.sync.visibleEvents.first?.attendees, ["a@example.test"])
        XCTAssertTrue(CalendarVisuals.isResource("C_1885@Resource.Calendar.Google.com"))
        XCTAssertFalse(CalendarVisuals.isResource("guojing@sea.com"))
    }

    /// 重启后进入日历不空白：预热只取日历列表，按主日历 ID 认出同一账号后立即显示缓存，不运行工作流。
    func testWarmUpShowsOwnCacheWithoutRunningWorkflowAndHidesForeignCache() async throws {
        let own = try make()
        try GoogleCalendarCache(root: own.root).update {
            $0 = .init(calendars: [.init(id: "owner@example.test", summary: "我的日历", primary: true, selected: true)], events: [
                .init(id: "owner@example.test/cached", calendarId: "owner@example.test", eventId: "cached", summary: "上次同步的会议",
                      isAllDay: true, startDate: "2026-12-10", endDate: "2026-12-10")
            ])
        }
        own.sync.warmUp(); await own.sync.waitForOperation()
        XCTAssertEqual(own.sync.status, .ready)
        XCTAssertEqual(own.sync.visibleEvents.map(\.id), ["owner@example.test/cached"])
        XCTAssertEqual(own.server.runCount, 0, "预热不运行工作流")

        let foreign = try make()
        try GoogleCalendarCache(root: foreign.root).update {
            $0 = .init(calendars: [.init(id: "someone-else@example.test", summary: "旧账号", primary: true, selected: true)], events: [
                .init(id: "someone-else@example.test/old", calendarId: "someone-else@example.test", eventId: "old", summary: "旧会议",
                      isAllDay: true, startDate: "2026-12-10", endDate: "2026-12-10")
            ])
        }
        foreign.sync.warmUp(); await foreign.sync.waitForOperation()
        XCTAssertTrue(foreign.sync.visibleEvents.isEmpty, "别的 Google 账号留下的缓存不能显示")
    }
}
