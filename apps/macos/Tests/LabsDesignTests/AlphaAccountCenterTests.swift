import XCTest
import LabsAlpha
@testable import LabsDesign

// AlphaAccountCenter：登录联动、可用性自动检查、导入授权配置、凭证不落明文。
// Keychain 用每次运行唯一的 service；网络全部回放；临时文件只进 apps/macos/.build/pc11-tmp/。
@MainActor
final class AlphaAccountCenterTests: XCTestCase {
    // 每个测试类用独立 service 名（同 PC04 约定）
    private let service = "io.insea.labs-design.alpha.tests.alpha-account." + UUID().uuidString
    private var store: KeychainCredentialStore!
    private var browser: AlphaAccountBrowserRecorder!
    private var tempDir: URL!

    private let cookie = "fakeCookie.Center-1"
    private let canvasToken = "fakeTokenImp.canvas_00001"

    override func setUp() {
        super.setUp()
        AlphaAccountReplayProtocol.reset()
        store = KeychainCredentialStore(service: service)
        store.removeAll()
        browser = AlphaAccountBrowserRecorder()
        tempDir = Pc11DesignTemp.subdirectory()
    }

    override func tearDown() {
        AlphaAccountReplayProtocol.reset()
        store.removeAll()
        store = nil
        browser = nil
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func makeCenter(session: URLSession? = nil,
                            transport: FakeAlphaTransport? = nil,
                            storage: AlphaLoginStorage? = nil,
                            pollInterval: TimeInterval = 0.02) -> (center: AlphaAccountCenter, transport: FakeAlphaTransport) {
        let transport = transport ?? FakeAlphaTransport()
        let browser = self.browser!
        let login = AlphaLogin(
            config: AlphaLoginConfig(pollInterval: pollInterval, timeout: 5, requestTimeout: 2),
            storage: storage ?? KeychainLoginStorage(store: store),
            session: session,
            openBrowser: { url in browser.record(url) })
        let checker = AlphaAccessChecker(credentials: store, transport: transport,
                                         session: { login.accountSession.current.session })
        return (AlphaAccountCenter(login: login, store: store, checker: checker), transport)
    }

    private func json(_ string: String) -> Data { Data(string.utf8) }

    func testLoginFlowDrivesCenterStateAndChecks() async throws {
        AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"token":"poll-token-c","oneTimeToken":"one-time-c"}"#)))
        AlphaAccountReplayProtocol.enqueue(.init(headers: ["Content-Type": "application/json",
                                                           "Set-Cookie": "session=\(cookie); Path=/; HttpOnly"],
                                                 body: json(#"{"state":"AUTHENTICATED"}"#)))
        AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"profile":{"id":5,"name":"回放账号"}}"#)))
        let (center, transport) = makeCenter(session: AlphaAccountReplayProtocol.makeSession())

        await center.restore()
        XCTAssertEqual(center.loginState.status, .signedOut)
        // 恢复后后台自动检查：无凭据、未登录 → 全部 missing，不发起 access 调用
        let restored = await waitForCondition { center.availability["4076"] != nil }
        XCTAssertTrue(restored)
        XCTAssertEqual(center.availability["4076"]?.first { $0.role == "generate" }?.availability, .missing)
        XCTAssertEqual(transport.accessCalls.count, 0)

        center.signIn()
        let signedIn = await waitForCondition { center.loginState.status == .signedIn }
        XCTAssertTrue(signedIn)
        XCTAssertEqual(center.loginState.profile?.name, "回放账号")
        XCTAssertEqual(store.session(), cookie)
        XCTAssertEqual(browser.urls,
                       [URL(string: "https://ai.insea.io/webapi/seaauth/login?token=one-time-c")!])

        // 登录后账号路径参与检查（假传输默认 accepted）
        let checked = await waitForCondition {
            center.availability["4076"]?.first { $0.role == "generate" }?.availability == .status(.accepted)
        }
        XCTAssertTrue(checked, "登录后应自动重查并走账号路径")
        XCTAssertFalse(transport.accessCalls.isEmpty)
        XCTAssertEqual(transport.accessCalls.first?.credential, .account(session: cookie))

        center.signOut()
        let signedOut = await waitForCondition { center.loginState.status == .signedOut }
        XCTAssertTrue(signedOut)
        XCTAssertNil(store.session(), "退出登录清除 Keychain 会话")
    }

    func testCancelWaitingLogin() async throws {
        AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
        for _ in 0..<60 { AlphaAccountReplayProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#))) }
        let (center, _) = makeCenter(session: AlphaAccountReplayProtocol.makeSession(), pollInterval: 0.05)
        await center.restore()
        center.signIn()
        let waiting = await waitForCondition { center.loginState.status == .waiting }
        XCTAssertTrue(waiting)
        let opened = await waitForCondition { !self.browser.urls.isEmpty }
        XCTAssertTrue(opened)
        center.cancelSignIn()
        let signedOut = await waitForCondition { center.loginState.status == .signedOut && self.centerIssueNil(center) }
        XCTAssertTrue(signedOut)
        XCTAssertNil(store.session(), "取消不得写入会话")
    }

    private func centerIssueNil(_ center: AlphaAccountCenter) -> Bool { center.loginState.issue == nil }

    func testImportConfigurationWritesKeychainAndRefreshes() async throws {
        let (center, transport) = makeCenter()
        await center.restore()
        center.selectProject("4336")
        center.importConfiguration(text: """
        ALPHA_4336_CANVAS_WORKFLOW_ID=28188
        ALPHA_4336_CANVAS_TOKEN=\(canvasToken)
        ALPHA_ILLUSTRATION_WORKFLOW_ID=28049
        UNKNOWN_KEY=whatever
        """)

        let report = try XCTUnwrap(center.importReport)
        XCTAssertEqual(report.imported, ["4336/canvas"])
        XCTAssertTrue(report.skipped.contains(.init("ALPHA_ILLUSTRATION_TOKEN", "缺少令牌，该角色未导入")))
        XCTAssertTrue(report.skipped.contains(.init("UNKNOWN_KEY", "键不在模板中，已忽略")))
        XCTAssertNil(center.importIssue)
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.workflowId, "28188")
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.credential, .token(canvasToken))

        // 导入后自动重查：generate/refine 经 canvas 统一工作流，同一凭证只查一次
        let checked = await waitForCondition { center.availability["4336"] != nil }
        XCTAssertTrue(checked)
        XCTAssertEqual(center.availability["4336"]?.first { $0.role == "generate" }?.availability, .status(.accepted))
        XCTAssertEqual(center.availability["4336"]?.first { $0.role == "refine" }?.availability, .status(.accepted))
        XCTAssertEqual(transport.accessCalls.count, 1, "canvas 统一凭证只查一次")
        XCTAssertEqual(transport.accessCalls.first?.workflowId, "28188")
    }

    func testImportInvalidConfigurationReportsIssue() async throws {
        let (center, _) = makeCenter()
        center.importConfiguration(text: "ALPHA_CANVAS_TOKEN=短\n")
        XCTAssertEqual(center.importIssue, "授权配置无效：存在重复键，或令牌/工作流 id 格式不符。")
        XCTAssertNil(center.importReport)
        XCTAssertNil(store.credential(role: "canvas", project: "4076"))
    }

    func testNoPlaintextResidueAfterImport() async throws {
        let fusionToken = "fakeTokenImp.fusion_00001"
        let (center, _) = makeCenter()
        // 模拟「导入授权配置」：文件读入内存 → 导入 Keychain → 临时文件删除
        let envFile = tempDir.appendingPathComponent("node-canvas.env")
        let text = """
        ALPHA_4336_CANVAS_WORKFLOW_ID=28188
        ALPHA_4336_CANVAS_TOKEN=\(canvasToken)
        ALPHA_FUSION_WORKFLOW_ID=28243
        ALPHA_FUSION_TOKEN=\(fusionToken)
        """
        try text.write(to: envFile, atomically: true, encoding: .utf8)
        let read = try String(contentsOf: envFile, encoding: .utf8)
        center.importConfiguration(text: read)
        try FileManager.default.removeItem(at: envFile)
        XCTAssertNotNil(center.importReport)

        // 1) 临时目录无令牌原文
        let leftovers = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        for file in leftovers {
            let content = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            XCTAssertFalse(content.contains(canvasToken))
            XCTAssertFalse(content.contains(fusionToken))
        }
        // 2) UserDefaults 无令牌原文
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            let haystack = "\(key)=\(value)"
            XCTAssertFalse(haystack.contains(canvasToken), "UserDefaults 残留令牌明文：\(key)")
            XCTAssertFalse(haystack.contains(fusionToken), "UserDefaults 残留令牌明文：\(key)")
        }
        // 3) 报告不含任何值
        let reportText = "\(center.importReport!)"
        XCTAssertFalse(reportText.contains(canvasToken))
        XCTAssertFalse(reportText.contains(fusionToken))
        // 4) Keychain 里是完整值（唯一的存放处）
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.credential, .token(canvasToken))
        XCTAssertEqual(store.credential(role: "fusion", project: "4076")?.credential, .token(fusionToken))
    }

    func testSharedCenterIsInertUnderTests() async {
        // 测试进程内 shared 自动降级为惰性实例：不触 Keychain、不发网络、不自动恢复
        let shared = AlphaAccountCenter.shared
        shared.ensureChecked()
        let checked = await waitForCondition(timeout: 0.5) { !shared.availability.isEmpty }
        XCTAssertFalse(checked, "惰性 shared 不得发起检查")
        shared.signIn()
        await shared.restore()
        let changed = await waitForCondition(timeout: 0.5) { shared.loginState.status != .restoring }
        XCTAssertFalse(changed, "惰性 shared 不得改变登录状态")
        XCTAssertEqual(shared.loginState.status, .restoring)
    }
}

@MainActor
final class AlphaSettingsTabRequestTests: XCTestCase {
    func testTabRequestIsClearedAfterConsumption() {
        let center = AlphaAccountCenter.shared
        center.requestAccountTab()
        XCTAssertEqual(center.settingsTabRequest, "账号")
        center.clearTabRequest()
        XCTAssertNil(center.settingsTabRequest)
    }
}
