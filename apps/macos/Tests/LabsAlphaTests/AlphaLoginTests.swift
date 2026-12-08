import XCTest
import LabsGraphCore
import LabsAlpha

// AlphaLogin：登录流程全部走 ReplayURLProtocol 回放，不访问真实网络；打开浏览器是注入闭包，只记录 URL。
// 会话与令牌均为满足格式校验的假字符串；Keychain 用每次运行唯一的 service，用例前后清空。
final class AlphaLoginTests: XCTestCase {
    // 每个测试类用独立 service 名（同 PC04 约定），多个 worktree 并发跑验收也不互相清除
    private let service = "io.insea.labs-design.alpha.tests.alpha-login." + UUID().uuidString
    private var store: KeychainCredentialStore!
    private var session: URLSession!
    private var browser: BrowserRecorder!
    private var states: StateRecorder!
    private var tempDir: URL!

    private let cookie = "fakeCookie.Value-123"

    final class BrowserRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [URL] = []
        var urls: [URL] { lock.withLock { recorded } }
        func record(_ url: URL) { lock.withLock { recorded.append(url) } }
    }

    final class StateRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [AlphaLoginState] = []
        var states: [AlphaLoginState] { lock.withLock { recorded } }
        func record(_ state: AlphaLoginState) { lock.withLock { recorded.append(state) } }
    }

    override func setUp() {
        super.setUp()
        ReplayURLProtocol.reset()
        store = KeychainCredentialStore(service: service)
        store.removeAll()
        session = ReplayURLProtocol.makeSession()
        browser = BrowserRecorder()
        states = StateRecorder()
        tempDir = Pc11Temp.subdirectory()
    }

    override func tearDown() {
        ReplayURLProtocol.reset()
        store.removeAll()
        store = nil
        session = nil
        browser = nil
        states = nil
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func makeLogin(storage: AlphaLoginStorage? = nil,
                           pollInterval: TimeInterval = 0.02,
                           timeout: TimeInterval = 5,
                           requestTimeout: TimeInterval = 2) -> AlphaLogin {
        let browser = self.browser!
        let states = self.states!
        return AlphaLogin(
            config: AlphaLoginConfig(pollInterval: pollInterval, timeout: timeout, requestTimeout: requestTimeout),
            storage: storage ?? KeychainLoginStorage(store: store),
            session: session,
            openBrowser: { url in browser.record(url) },
            onChange: { state in states.record(state) })
    }

    /// 源语义：`login()` 只在 signedOut 下启动；先恢复（空存储 → signedOut）。
    private func makeSignedOutLogin(storage: AlphaLoginStorage? = nil,
                                    pollInterval: TimeInterval = 0.02,
                                    timeout: TimeInterval = 5,
                                    requestTimeout: TimeInterval = 2) async -> AlphaLogin {
        let login = makeLogin(storage: storage, pollInterval: pollInterval, timeout: timeout, requestTimeout: requestTimeout)
        _ = await login.restore()
        return login
    }

    private func json(_ string: String) -> Data { Data(string.utf8) }

    private func enqueueSuccessLogin(cookie: String, name: String) {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"poll-token-1","oneTimeToken":"one-time-1"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#)))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "application/json",
                                                  "Set-Cookie": "session=\(cookie); Path=/; HttpOnly"],
                                        body: json(#"{"state":"AUTHENTICATED"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"profile":{"id":9,"name":"\#(name)"}}"#)))
    }

    // MARK: - 登录

    func testLoginSuccessWritesKeychainAndOpensEncodedURL() async throws {
        let oneTime = "ott+A/b=C?"
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"poll-token-abc","oneTimeToken":"\#(oneTime)"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#)))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "application/json",
                                                  "Set-Cookie": "session=\(cookie); Path=/; HttpOnly"],
                                        body: json(#"{"state":"AUTHENTICATED"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"profile":{"id":7,"name":"测试账号"}}"#)))

        let login = await makeSignedOutLogin()
        let final = await login.login()

        XCTAssertEqual(final.status, .signedIn)
        XCTAssertEqual(final.profile?.name, "测试账号")
        XCTAssertNil(final.issue)
        XCTAssertEqual(store.session(), cookie, "会话必须写入 Keychain（只进 Keychain）")
        XCTAssertEqual(login.accountSession.current.session, cookie, "AlphaSession 同步更新")
        XCTAssertTrue(login.accountSession.signedIn)
        XCTAssertEqual(browser.urls,
                       [URL(string: "https://ai.insea.io/webapi/seaauth/login?token=ott%2BA%2Fb%3DC%3F")!],
                       "打开浏览器的 URL 必须与源 encodeURIComponent 一致")
        XCTAssertEqual(states.states.map(\.status), [.signedOut, .waiting, .signedIn])

        let requests = ReplayURLProtocol.requests
        XCTAssertEqual(requests.count, 5)
        XCTAssertEqual(requests.first?.method, "POST")
        XCTAssertTrue(requests.first?.url.hasSuffix("/webapi/signin/session") == true)
        XCTAssertNil(requests.first?.body ?? nil, "初始化 POST 不带 body（源 data 为 undefined）")
        let polls = requests.filter { $0.url.hasSuffix("/webapi/signin/session/poll") }
        XCTAssertEqual(polls.count, 3, "两次 AUTHENTICATING 后第三次 AUTHENTICATED")
        for poll in polls {
            let body = try XCTUnwrap(poll.body)
            XCTAssertEqual(try JSONValue.parse(body), .object(["token": .string("poll-token-abc")]), "轮询 body 为 {token}")
        }
        let profile = try XCTUnwrap(requests.last)
        XCTAssertTrue(profile.url.hasSuffix("/webapi/profile"))
        XCTAssertEqual(profile.headers["Cookie"], "session=\(cookie)")
        XCTAssertNil(profile.headers["Authorization"], "账号请求不得携带 Authorization（同 alpha-session.js）")
    }

    func testLoginPollingTimesOut() async throws {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
        for _ in 0..<40 { ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#))) }
        let login = await makeSignedOutLogin(pollInterval: 0.05, timeout: 0.3)
        let started = Date()
        let final = await login.login()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .timeout)
        XCTAssertLessThan(Date().timeIntervalSince(started), 3)
        XCTAssertNil(store.session(), "超时不写入会话")
        XCTAssertFalse(login.accountSession.signedIn)
        XCTAssertGreaterThanOrEqual(ReplayURLProtocol.requests.filter { $0.url.hasSuffix("/poll") }.count, 2)
    }

    func testUserCancelStopsPollingWithoutIssue() async throws {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
        for _ in 0..<60 { ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#))) }
        let login = await makeSignedOutLogin(pollInterval: 0.05, timeout: 30)
        async let pending = login.login()
        let reachedWaiting = await waitForCondition { login.state.status == .waiting }
        XCTAssertTrue(reachedWaiting)
        let opened = await waitForCondition { !self.browser.urls.isEmpty }
        XCTAssertTrue(opened)
        let cancelled = await login.cancel()
        XCTAssertEqual(cancelled.status, .signedOut)
        XCTAssertNil(cancelled.issue, "用户取消不是问题码")
        _ = await pending
        XCTAssertNil(store.session(), "取消不得写入会话")
        XCTAssertEqual(login.state.status, .signedOut)
        XCTAssertFalse(login.accountSession.signedIn)
    }

    func testLoginInitFailureServerError() async throws {
        ReplayURLProtocol.enqueue(.init(status: 500, body: json(#"{"error":"x"}"#)))
        let login = await makeSignedOutLogin()
        let final = await login.login()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .unavailable)
        XCTAssertTrue(browser.urls.isEmpty, "初始化失败不得打开浏览器")
    }

    func testLoginInitFailureForbidden() async throws {
        ReplayURLProtocol.enqueue(.init(status: 403))
        let login = await makeSignedOutLogin()
        let final = await login.login()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .accessDenied, "源 post 对 HTTP 403 抛 accessDenied")
        XCTAssertTrue(browser.urls.isEmpty)
    }

    func testLoginInitFailureMissingFields() async throws {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"","oneTimeToken":"x"}"#)))
        let login = await makeSignedOutLogin()
        let final = await login.login()
        XCTAssertEqual(final.issue, .unavailable)
        XCTAssertTrue(browser.urls.isEmpty)
    }

    func testAuthenticatedWithoutSetCookieFails() async throws {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATED"}"#)))   // 无 Set-Cookie
        let login = await makeSignedOutLogin()
        let final = await login.login()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .unavailable)
        XCTAssertNil(store.session())
        XCTAssertFalse(login.accountSession.signedIn)
    }

    func testLoginDeduplicatesConcurrentCalls() async throws {
        enqueueSuccessLogin(cookie: cookie, name: "并发")
        let login = await makeSignedOutLogin()
        async let first = login.login()
        async let second = login.login()
        let results = await [first, second]
        XCTAssertEqual(results[0], results[1])
        XCTAssertEqual(results[0].status, .signedIn)
        let inits = ReplayURLProtocol.requests.filter { $0.url.hasSuffix("/webapi/signin/session") && !$0.url.contains("/poll") }
        XCTAssertEqual(inits.count, 1, "并发 login 归并为同一次操作（源 operation 复用）")
    }

    func testSignedInButSessionStorageFails() async throws {
        let storage = InMemoryLoginStorage()
        storage.failWrite = true
        enqueueSuccessLogin(cookie: cookie, name: "戊")
        let login = await makeSignedOutLogin(storage: storage)
        let final = await login.login()
        XCTAssertEqual(final.status, .signedIn)
        XCTAssertEqual(final.issue, .sessionOnly, "Keychain 写不进去时标 sessionOnly（源语义）")
        XCTAssertEqual(login.accountSession.current.session, cookie, "内存会话本次启动内可用")
    }

    func testProfileFailureAfterAuthenticated() async throws {
        // AUTHENTICATED 且拿到会话 cookie，但取资料失败：500 → unavailable；401 → expired（源 profileFor）
        for (status, expected) in [(500, AlphaLoginIssue.unavailable), (401, .expired)] {
            ReplayURLProtocol.reset()
            store.removeAll()
            ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
            ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "application/json",
                                                      "Set-Cookie": "session=\(cookie); Path=/"],
                                            body: json(#"{"state":"AUTHENTICATED"}"#)))
            ReplayURLProtocol.enqueue(.init(status: status))
            let login = await makeSignedOutLogin()
            let final = await login.login()
            XCTAssertEqual(final.status, .signedOut)
            XCTAssertEqual(final.issue, expected, "profile HTTP \(status)")
            XCTAssertNil(store.session(), "取资料失败不得写入会话")
        }
    }

    // MARK: - 恢复

    func testRestoreValidSession() async throws {
        try store.storeSession(cookie)
        ReplayURLProtocol.enqueue(.init(body: json(#"{"profile":{"id":3,"name":"乙"}}"#)))
        let login = makeLogin()
        let final = await login.restore()
        XCTAssertEqual(final.status, .signedIn)
        XCTAssertEqual(final.profile?.name, "乙")
        XCTAssertTrue(login.accountSession.signedIn)
        XCTAssertEqual(login.accountSession.current.session, cookie)
        let request = try XCTUnwrap(ReplayURLProtocol.requests.first)
        XCTAssertTrue(request.url.hasSuffix("/webapi/profile"))
        XCTAssertEqual(request.headers["Cookie"], "session=\(cookie)")
    }

    func testRestoreExpiredClearsSession() async throws {
        for status in [401, 403] {
            ReplayURLProtocol.reset()
            store.removeAll()
            try store.storeSession(cookie)
            ReplayURLProtocol.enqueue(.init(status: status))
            let login = makeLogin()
            let final = await login.restore()
            XCTAssertEqual(final.status, .signedOut)
            XCTAssertEqual(final.issue, .expired)
            XCTAssertNil(store.session(), "过期会话必须从 Keychain 清除（HTTP \(status)）")
        }
    }

    func testRestoreNetworkFailureKeepsSession() async throws {
        try store.storeSession(cookie)
        // 不入队回放 → 请求直接失败（不访问真实网络）
        let login = makeLogin()
        let final = await login.restore()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .restoreFailed)
        XCTAssertEqual(store.session(), cookie, "网络失败不清除本地会话（源仅在 expired 时清除）")
        XCTAssertFalse(login.accountSession.signedIn, "内存态未登录")
    }

    func testRestoreWithoutSavedSession() async throws {
        let final = await makeLogin().restore()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertNil(final.issue)
        XCTAssertTrue(ReplayURLProtocol.requests.isEmpty, "没有保存的会话时不应发请求")
    }

    func testRestoreStorageReadFailure() async throws {
        let storage = InMemoryLoginStorage()
        storage.failRead = true
        let login = makeLogin(storage: storage)
        let final = await login.restore()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertEqual(final.issue, .restoreFailed, "存储读取失败按 restoreFailed 处理（源非 ENOENT 错误）")
    }

    // MARK: - 退出与失效

    func testLogoutClearsSession() async throws {
        enqueueSuccessLogin(cookie: cookie, name: "丙")
        let login = await makeSignedOutLogin()
        _ = await login.login()
        XCTAssertNotNil(store.session())
        let final = await login.logout()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertNil(final.issue)
        XCTAssertNil(store.session(), "退出登录清除 Keychain 会话")
        XCTAssertNil(login.accountSession.current.session)
        XCTAssertFalse(login.accountSession.signedIn)
        XCTAssertTrue(states.states.contains { $0.status == .signingOut }, "退出过程经过 signingOut")
    }

    func testLogoutCancelsPendingLogin() async throws {
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"t1","oneTimeToken":"o1"}"#)))
        for _ in 0..<60 { ReplayURLProtocol.enqueue(.init(body: json(#"{"state":"AUTHENTICATING"}"#))) }
        let login = await makeSignedOutLogin(pollInterval: 0.05, timeout: 30)
        async let pending = login.login()
        let reachedWaiting = await waitForCondition { login.state.status == .waiting }
        XCTAssertTrue(reachedWaiting)
        let opened = await waitForCondition { !self.browser.urls.isEmpty }
        XCTAssertTrue(opened)
        let final = await login.logout()
        XCTAssertEqual(final.status, .signedOut)
        XCTAssertNil(final.issue)
        _ = await pending
        XCTAssertNil(store.session())
        XCTAssertEqual(login.state.status, .signedOut)
    }

    func testExpiredCallbackDuringRun() async throws {
        enqueueSuccessLogin(cookie: cookie, name: "丁")
        let login = await makeSignedOutLogin()
        _ = await login.login()
        XCTAssertEqual(login.state.status, .signedIn)
        let snapshot = login.accountSession.current
        login.accountSession.expire(snapshot)   // PC04：传输层收到 401 时走这里
        let expiredState = await waitForCondition { login.state.status == .signedOut && login.state.issue == .expired }
        XCTAssertTrue(expiredState, "运行中会话失效：signedOut + expired")
        XCTAssertNil(store.session(), "失效后清除 Keychain 会话")
        XCTAssertFalse(login.accountSession.signedIn)
        XCTAssertTrue(states.states.contains { $0.status == .signingOut })
        // 旧快照重复失效不得再次触发（防误杀，源 active 语义）
        login.accountSession.expire(snapshot)
        XCTAssertEqual(login.state.status, .signedOut)
    }

    // MARK: - 单元：cookie 解析与 URL 编码

    func testSessionCookieParsing() throws {
        let url = URL(string: "https://ai.insea.io/")!
        let merged = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
            "Set-Cookie": "a=1; Path=/, session=abc.def-9; Path=/; HttpOnly, other=2"]))
        XCTAssertEqual(AlphaLogin.sessionCookie(from: merged), "abc.def-9", "多条 Set-Cookie 合并成行也要取到 session")
        let invalid = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
            "Set-Cookie": "session=带空格 非法; Path=/"]))
        XCTAssertNil(AlphaLogin.sessionCookie(from: invalid), "非法字符的会话值拒绝（validCookie）")
        let none = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
            "Set-Cookie": "theme=dark"]))
        XCTAssertNil(AlphaLogin.sessionCookie(from: none))
    }

    func testLoginURLEncodingMatchesEncodeURIComponent() {
        XCTAssertEqual(AlphaLogin.encodeURIComponent("ab+c/d=e?f 中"), "ab%2Bc%2Fd%3De%3Ff%20%E4%B8%AD")
        let url = AlphaLogin.loginURL(base: URL(string: "https://ai.insea.io")!, oneTimeToken: "x+y/z?")
        XCTAssertEqual(url.absoluteString, "https://ai.insea.io/webapi/seaauth/login?token=x%2By%2Fz%3F")
    }

    // MARK: - 凭证不落明文

    func testNoPlaintextResidueAfterLoginAndLogout() async throws {
        let secret = "fakeCookie.Secret-777"
        let pollToken = "poll-secret-888"
        ReplayURLProtocol.enqueue(.init(body: json(#"{"token":"\#(pollToken)","oneTimeToken":"one-time-9"}"#)))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "application/json",
                                                  "Set-Cookie": "session=\(secret); Path=/; HttpOnly"],
                                        body: json(#"{"state":"AUTHENTICATED"}"#)))
        ReplayURLProtocol.enqueue(.init(body: json(#"{"profile":{"id":1,"name":"甲"}}"#)))
        let login = await makeSignedOutLogin()
        _ = await login.login()
        XCTAssertEqual(store.session(), secret)

        // 1) 登录流程不在临时目录写任何文件
        let files = (try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let content = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            XCTAssertFalse(content.contains(secret), "临时目录残留会话明文：\(file.lastPathComponent)")
            XCTAssertFalse(content.contains(pollToken), "临时目录残留令牌明文：\(file.lastPathComponent)")
        }
        // 2) UserDefaults 没有会话/令牌原文
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            let haystack = "\(key)=\(value)"
            XCTAssertFalse(haystack.contains(secret), "UserDefaults 残留会话明文：\(key)")
            XCTAssertFalse(haystack.contains(pollToken), "UserDefaults 残留令牌明文：\(key)")
        }
        // 3) 打开浏览器的 URL 不含会话与轮询令牌（只有一次性 oneTimeToken）
        let opened = try XCTUnwrap(browser.urls.first)
        XCTAssertFalse(opened.absoluteString.contains(secret))
        XCTAssertFalse(opened.absoluteString.contains(pollToken))
        // 4) 状态对象不含会话原文
        XCTAssertFalse("\(login.state)".contains(secret))
        // 5) 打码只允许前 4 位 + …
        XCTAssertEqual(AlphaSecret.masked(secret), "fake…")

        _ = await login.logout()
        XCTAssertNil(store.session(), "退出后 Keychain 无会话")
    }
}
