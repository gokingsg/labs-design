import AppKit
import SwiftUI
import XCTest
import LabsAlpha
@testable import LabsDesign

// 账号页四态离屏快照（未配置 / 已配置但无权限 / 可用 / 等待浏览器授权），数据全部来自回放与假传输。
// PNG 只在 PC11_SNAPSHOTS=1 时写入 docs/evidence/PC11/；断言始终运行。
@MainActor
final class AlphaAccountSnapshotTests: XCTestCase {
    // 每个测试类用独立 service 名（同 PC04 约定）
    private let service = "io.insea.labs-design.alpha.tests.alpha-snapshot." + UUID().uuidString
    private var store: KeychainCredentialStore!
    private var browser: AlphaAccountBrowserRecorder!

    override func setUp() {
        super.setUp()
        AlphaAccountReplayProtocol.reset()
        store = KeychainCredentialStore(service: service)
        store.removeAll()
        browser = AlphaAccountBrowserRecorder()
    }

    override func tearDown() {
        AlphaAccountReplayProtocol.reset()
        store.removeAll()
        store = nil
        browser = nil
        super.tearDown()
    }

    private func makeCenter(transport: FakeAlphaTransport = FakeAlphaTransport(),
                            session: URLSession? = nil,
                            pollInterval: TimeInterval = 0.02) -> AlphaAccountCenter {
        let browser = self.browser!
        let login = AlphaLogin(
            config: AlphaLoginConfig(pollInterval: pollInterval, timeout: 5, requestTimeout: 2),
            storage: KeychainLoginStorage(store: store),
            session: session,
            openBrowser: { url in browser.record(url) })
        let checker = AlphaAccessChecker(credentials: store, transport: transport,
                                         session: { login.accountSession.current.session })
        return AlphaAccountCenter(login: login, store: store, checker: checker)
    }

    private func json(_ string: String) -> Data { Data(string.utf8) }

    func testAccountSettingsStates() async throws {
        _ = NSApplication.shared

        // 未配置：无凭据、未登录 → 各角色「缺少凭据」
        let empty = makeCenter()
        await empty.restore()
        try await settle(empty)
        try render(empty, name: "账号-未配置")

        // 已配置但无权限：canvas 令牌已导入，平台回放 denied
        let deniedTransport = FakeAlphaTransport()
        deniedTransport.accessResults["27956"] = .denied
        try store.store(workflowId: "27956", token: "fakeTokenShot.denied_0001", role: "canvas", project: "4076")
        let denied = makeCenter(transport: deniedTransport)
        await denied.restore()
        try await settle(denied)
        try render(denied, name: "账号-已配置但无权限")

        // 可用：同一凭据，平台回放 accepted
        let ready = makeCenter()
        await ready.restore()
        try await settle(ready)
        try render(ready, name: "账号-可用")

        // 等待浏览器授权：轮询始终 AUTHENTICATING（回放），处于 waiting 状态
        AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"token":"t-shot","oneTimeToken":"o-shot"}"#)))
        for _ in 0..<80 { AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#))) }
        let waiting = makeCenter(session: AlphaAccountReplayProtocol.makeSession(), pollInterval: 0.05)
        await waiting.restore()
        waiting.signIn()
        let isWaiting = await waitForCondition { waiting.loginState.status == .waiting }
        XCTAssertTrue(isWaiting)
        let opened = await waitForCondition { !self.browser.urls.isEmpty }
        XCTAssertTrue(opened)
        try render(waiting, name: "账号-等待浏览器授权")
        waiting.cancelSignIn()
        let cancelled = await waitForCondition { waiting.loginState.status == .signedOut }
        XCTAssertTrue(cancelled, "快照后清理：取消进行中的登录")
    }

    /// 等后台可用性检查完成并让 SwiftUI 布局稳定。
    private func settle(_ center: AlphaAccountCenter) async throws {
        let checked = await waitForCondition { center.availability[center.project] != nil }
        XCTAssertTrue(checked, "后台检查应完成")
    }

    private func render(_ center: AlphaAccountCenter, name: String) throws {
        let host = NSHostingView(rootView: AlphaSettingsView(center: center)
            .environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 700, height: 680),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, 700)
        if ProcessInfo.processInfo.environment["PC11_SNAPSHOTS"] == "1" {
            let directory = Self.repo.appendingPathComponent("docs/evidence/PC11")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent("\(name).png"))
        }
    }

    private static var repo: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { path, _ in path.deletingLastPathComponent() }
    }
}
