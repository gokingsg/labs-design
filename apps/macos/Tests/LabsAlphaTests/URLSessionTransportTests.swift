import XCTest
import LabsGraphCore
import LabsAlpha

// URLSessionAlphaTransport 的 URLProtocol 回放测试。所有「平台响应」都是手写样例，不是真实平台输出；
// 测试全程不访问真实网络（ReplayURLProtocol 拦截）。
final class URLSessionTransportTests: XCTestCase {
    private let base = URL(string: "https://alpha.test")!
    private let token = AlphaCredential.token("fakeTokenE-main-00000001")

    override func setUp() {
        super.setUp()
        ReplayURLProtocol.reset()
    }

    private func makeTransport(accountSession: AlphaSession? = nil,
                               alternate: AlphaCredential? = nil,
                               requestTimeout: TimeInterval = 30,
                               resourceTimeout: TimeInterval = 60) -> URLSessionAlphaTransport {
        URLSessionAlphaTransport(base: base,
                                 session: ReplayURLProtocol.makeSession(requestTimeout: requestTimeout,
                                                                        resourceTimeout: resourceTimeout),
                                 accountSession: accountSession,
                                 alternateCredential: { alternate })
    }

    private func sse(_ frames: [(String, String)]) -> Data {
        Data(frames.map { "event: \($0)\ndata: \($1)\n\n" }.joined().utf8)
    }

    // MARK: - run

    func testRunSuccessViaSSE() async throws {
        ReplayURLProtocol.enqueue(.init(
            headers: ["Content-Type": "text/event-stream"],
            chunks: [sse([("node.finished", #"{"id":"n1"}"#),
                          ("workflow.completed", #"{"status":"succeeded","outputs":{"plan":"主视觉"},"elapsed_time_ms":1200,"request_id":"req-9"}"#)])]))
        let result = try await makeTransport().run(workflowId: "27956", input: ["brief": "主视觉"], credential: token)
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertFalse(result.mock, "真实传输的结果 mock 必须为 false")
        XCTAssertEqual(result.outputs["plan"], "主视觉")
        XCTAssertEqual(result.elapsedMs, 1200)
        XCTAssertEqual(result.requestId, "req-9")
        let sent = ReplayURLProtocol.requests.first
        XCTAssertEqual(sent?.method, "POST")
        XCTAssertEqual(sent?.url, "https://alpha.test/api/workflows/27956/run?stream=true")
        XCTAssertEqual(sent?.headers["Authorization"], "Bearer fakeTokenE-main-00000001")
        XCTAssertEqual(sent?.headers["Accept"], "text/event-stream")
        XCTAssertEqual((try? JSONValue.parse(sent?.body ?? Data()))?["brief"], "主视觉")
    }

    func testRunHTTP401ReturnsFailedResult() async throws {
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data(#"{"error":{"message":"令牌无效"}}"#.utf8)))
        let result = try await makeTransport().run(workflowId: "27956", input: [:], credential: token)
        XCTAssertEqual(result.status, .failed)
        XCTAssertEqual(result.errorMessage, "令牌无效")
        XCTAssertFalse(result.mock)
    }

    func testRunNonSSEJsonResult() async throws {
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"data":{"status":"succeeded","outputs":{"plan":"x"},"elapsed_time_ms":5}}"#.utf8)))
        let result = try await makeTransport().run(workflowId: "27956", input: [:], credential: token)
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.outputs["plan"], "x")
        XCTAssertEqual(result.elapsedMs, 5)
    }

    // MARK: - runStream

    func testRunStreamYieldsEventsAndStopsAtTerminal() async throws {
        ReplayURLProtocol.enqueue(.init(
            headers: ["Content-Type": "text/event-stream"],
            chunks: [sse([("node.finished", #"{"id":"n1"}"#),
                          ("workflow.completed", #"{"status":"succeeded","outputs":{},"request_id":"r-1"}"#),
                          ("node.finished", #"{"id":"n2"}"#)])]))
        var names: [String] = []
        for try await event in makeTransport().runStream(workflowId: "27956", input: [:], credential: token) {
            names.append(event.name)
        }
        XCTAssertEqual(names, ["node.finished", "workflow.completed"], "终止帧后不得再产出事件")
    }

    func testRunStreamAbortedTerminalFrame() async throws {
        ReplayURLProtocol.enqueue(.init(
            headers: ["Content-Type": "text/event-stream"],
            chunks: [sse([("auth.denied", #"{"message":"账号无权运行该工作流"}"#)])]))
        var events: [AlphaStreamEvent] = []
        for try await event in makeTransport().runStream(workflowId: "27956", input: [:], credential: token) {
            events.append(event)
        }
        XCTAssertEqual(events.count, 1)
        let result = events[0].terminalResult(requestId: nil, mock: false)
        XCTAssertEqual(result?.status, .aborted)
        XCTAssertEqual(result?.errorMessage, "账号无权运行该工作流")
    }

    func testRunStreamEndsWithoutTerminalThrowsChinese() async throws {
        ReplayURLProtocol.enqueue(.init(
            headers: ["Content-Type": "text/event-stream"],
            chunks: [sse([("node.finished", #"{"id":"n1"}"#)])]))
        do {
            for try await _ in makeTransport().runStream(workflowId: "27956", input: [:], credential: token) {}
            XCTFail("流中途断开必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .streamEnded)
            XCTAssertEqual(error.description, "平台连接提前结束，未收到完成事件。")
        }
    }

    func testRunStreamHTTP403Throws() async throws {
        ReplayURLProtocol.enqueue(.init(status: 403, body: Data(#"{"error":{"message":"无权限"}}"#.utf8)))
        do {
            for try await _ in makeTransport().runStream(workflowId: "27956", input: [:], credential: token) {}
            XCTFail("403 必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .http(status: 403, detail: "无权限"))
        }
    }

    func testRunTimeoutYieldsChineseError() async throws {
        ReplayURLProtocol.enqueue(.init(hang: true))
        do {
            _ = try await makeTransport(requestTimeout: 1, resourceTimeout: 2).run(workflowId: "27956", input: [:], credential: token)
            XCTFail("超时必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .timeout)
            XCTAssertEqual(error.description, "连接 Alpha 超时，请重试。")
        }
    }

    // MARK: - upload

    func testUploadSuccess() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pc04-upload.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"data":{"file_id":"file-777"}}"#.utf8)))
        let fileId = try await makeTransport().upload(workflowId: "27956", file: file, credential: token)
        XCTAssertEqual(fileId, "file-777")
        let sent = ReplayURLProtocol.requests.first
        XCTAssertEqual(sent?.url, "https://alpha.test/api/workflows/27956/upload")
        XCTAssertEqual(sent?.headers["Authorization"], "Bearer fakeTokenE-main-00000001")
        XCTAssertTrue(sent?.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=") ?? false)
        let bodyText = sent?.body.map { String(decoding: $0, as: UTF8.self) } ?? ""
        XCTAssertTrue(bodyText.contains(#"name="file"; filename="pc04-upload.png""#))
        XCTAssertTrue(bodyText.contains("Content-Type: image/png"))
    }

    func testUploadFailureKeepsSourceMessageShape() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pc04-upload2.png")
        try Data([0x00]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        ReplayURLProtocol.enqueue(.init(status: 500, body: Data("内部错误".utf8)))
        do {
            _ = try await makeTransport().upload(workflowId: "27956", file: file, credential: token)
            XCTFail("上传失败必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .uploadFailed(status: 500, detail: "内部错误"))
            XCTAssertEqual(error.description, "图片上传失败 HTTP 500: 内部错误")
        }
    }

    // MARK: - download

    func testDownloadSuccess() async throws {
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "image/png"], body: Data([1, 2, 3])))
        let (data, mime) = try await makeTransport().download(fileId: "f-1", workflowId: "27956", credential: token)
        XCTAssertEqual(Array(data), [1, 2, 3])
        XCTAssertEqual(mime, "image/png")
        XCTAssertEqual(ReplayURLProtocol.requests.first?.url, "https://alpha.test/api/files?id=f-1")
    }

    func testDownloadRetriesWithAlternateTokenOnce() async throws {
        // 源逻辑（index.js 文件代理）：主令牌失败时换另一个令牌重试一次。
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data("{}".utf8)))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "image/png"], body: Data([9, 9])))
        let alternate = AlphaCredential.token("fakeTokenE-alt-00000002")
        let (data, _) = try await makeTransport(alternate: alternate).download(fileId: "f-1", workflowId: "27956", credential: token)
        XCTAssertEqual(Array(data), [9, 9])
        XCTAssertEqual(ReplayURLProtocol.requests.count, 2)
        XCTAssertEqual(ReplayURLProtocol.requests[0].headers["Authorization"], "Bearer fakeTokenE-main-00000001")
        XCTAssertEqual(ReplayURLProtocol.requests[1].headers["Authorization"], "Bearer fakeTokenE-alt-00000002")
    }

    func testDownloadFailsWhenBothTokensRejected() async throws {
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data("{}".utf8)))
        ReplayURLProtocol.enqueue(.init(status: 404, body: Data("{}".utf8)))
        let alternate = AlphaCredential.token("fakeTokenE-alt-00000002")
        do {
            _ = try await makeTransport(alternate: alternate).download(fileId: "f-1", workflowId: "27956", credential: token)
            XCTFail("两个令牌都被拒必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .http(status: 404, detail: "文件获取失败"))
        }
        XCTAssertEqual(ReplayURLProtocol.requests.count, 2, "只重试一次")
    }

    // MARK: - access（令牌路径，checkAlphaToken）

    func testAccessTokenAcceptedViaEmptyMultipart() async throws {
        ReplayURLProtocol.enqueue(.init(status: 400, body: Data(#"{"error":{"code":"BAD_MULTIPART_REQUEST"}}"#.utf8)))
        let status = await makeTransport().access(workflowId: "27956", credential: token)
        XCTAssertEqual(status, .accepted)
        let sent = ReplayURLProtocol.requests.first
        XCTAssertEqual(sent?.method, "POST")
        XCTAssertEqual(sent?.url, "https://alpha.test/api/workflows/27956/upload")
        XCTAssertTrue(sent?.headers["Content-Type"]?.hasPrefix("multipart/form-data") ?? false)
    }

    func testAccessTokenDeniedUnreachableMissing() async throws {
        // 未配置 → missing（不发请求）
        let missing = await makeTransport().access(workflowId: "27956", credential: .token(""))
        XCTAssertEqual(missing, .missing)
        XCTAssertTrue(ReplayURLProtocol.requests.isEmpty)
        // 401 / 403 → denied
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data("{}".utf8)))
        ReplayURLProtocol.enqueue(.init(status: 403, body: Data("{}".utf8)))
        let transport = makeTransport()
        let unauthorized = await transport.access(workflowId: "27956", credential: token)
        let forbidden = await transport.access(workflowId: "27956", credential: token)
        XCTAssertEqual(unauthorized, .denied)
        XCTAssertEqual(forbidden, .denied)
        // 其它状态与网络错误 → unreachable
        ReplayURLProtocol.enqueue(.init(status: 500, body: Data("{}".utf8)))
        let serverError = await transport.access(workflowId: "27956", credential: token)
        XCTAssertEqual(serverError, .unreachable)
        // 400 但错误码不对 → unreachable（不接受模糊成功）
        ReplayURLProtocol.enqueue(.init(status: 400, body: Data(#"{"error":{"code":"OTHER"}}"#.utf8)))
        let wrongCode = await transport.access(workflowId: "27956", credential: token)
        XCTAssertEqual(wrongCode, .unreachable)
    }

    // MARK: - access（账号路径，resolveAccess）

    private func makeAccount(session: String = "fakeSession.cookie-value", revision: Int = 1,
                             onExpired: @escaping (Int) -> Void = { _ in }) -> AlphaSession {
        AlphaSession(session: session, revision: revision, onExpired: onExpired)
    }

    private func accountCredential(_ session: String = "fakeSession.cookie-value") -> AlphaCredential {
        .account(session: session)
    }

    func testAccessAccountAcceptedUsesCookieNotBearer() async throws {
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"versions":[{"id":3,"version":"1.0"},{"id":9,"version":"2.0"},{"id":10,"version":"草稿"}]}"#.utf8)))
        let account = makeAccount()
        let status = await makeTransport(accountSession: account).access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(status, .accepted)
        let sent = ReplayURLProtocol.requests.first
        XCTAssertEqual(sent?.url, "https://alpha.test/webapi/app/workflows/28188?webapp=true")
        XCTAssertEqual(sent?.headers["Cookie"], "session=fakeSession.cookie-value")
        XCTAssertNil(sent?.headers["Authorization"], "账号请求不得携带 Bearer（alpha-session.js 删除 authorization）")
    }

    func testAccessAccountStatusMapping() async throws {
        let account = makeAccount()
        let transport = makeTransport(accountSession: account)
        // WORKFLOW_APP_DISABLED → webAppDisabled
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"error":{"code":"WORKFLOW_APP_DISABLED"}}"#.utf8)))
        let disabled = await transport.access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(disabled, .webAppDisabled)
        // 403 → accountDenied
        ReplayURLProtocol.enqueue(.init(status: 403, body: Data("{}".utf8)))
        let denied = await transport.access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(denied, .accountDenied)
        // 无已发布版本 → noPublishedVersion（对应 HTTP 409 语义）
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"versions":[]}"#.utf8)))
        let noVersion = await transport.access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(noVersion, .noPublishedVersion)
        // 网络错误 → unreachable（enqueue 为空时回放协议报错）
        let unreachable = await transport.access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(unreachable, .unreachable)
    }

    func testAccessAccount401ExpiresSession() async throws {
        var expiredRevision: Int?
        let account = makeAccount(revision: 7, onExpired: { expiredRevision = $0 })
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data("{}".utf8)))
        let status = await makeTransport(accountSession: account).access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(status, .accountExpired)
        XCTAssertFalse(account.signedIn, "401 必须使会话失效")
        XCTAssertEqual(expiredRevision, 7)
        XCTAssertEqual(AlphaAccessCopy.message(for: status), "Alpha 登录已过期，请重新登录。")
    }

    // MARK: - 账号路径的 run / download

    func testAccountRunUsesWebapiVersionedEndpoint() async throws {
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"versions":[{"id":9,"version":"2.0"}]}"#.utf8)))
        ReplayURLProtocol.enqueue(.init(
            headers: ["Content-Type": "text/event-stream"],
            chunks: [sse([("workflow.completed", #"{"status":"succeeded","outputs":{"plan":"账号"}}"#)])]))
        let account = makeAccount()
        let result = try await makeTransport(accountSession: account)
            .run(workflowId: "28188", input: ["brief": "x"], credential: accountCredential())
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertFalse(result.mock)
        XCTAssertEqual(ReplayURLProtocol.requests.count, 2)
        let run = ReplayURLProtocol.requests[1]
        XCTAssertEqual(run.url, "https://alpha.test/webapi/app/workflows/28188/run/2.0?webapp=true&sse=true")
        XCTAssertEqual(run.headers["Cookie"], "session=fakeSession.cookie-value")
        XCTAssertNil(run.headers["Authorization"])
    }

    func testAccountRunCachesAccessCheck() async throws {
        // 15 秒缓存（alpha-session.js check）：同一工作流连续两次 run 只查一次访问。
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"versions":[{"id":9,"version":"2.0"}]}"#.utf8)))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "text/event-stream"],
                                        chunks: [sse([("workflow.completed", #"{"status":"succeeded"}"#)])]))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "text/event-stream"],
                                        chunks: [sse([("workflow.completed", #"{"status":"succeeded"}"#)])]))
        let account = makeAccount()
        let transport = makeTransport(accountSession: account)
        _ = try await transport.run(workflowId: "28188", input: [:], credential: accountCredential())
        _ = try await transport.run(workflowId: "28188", input: [:], credential: accountCredential())
        XCTAssertEqual(ReplayURLProtocol.requests.count, 3, "访问检查应命中缓存（1 次检查 + 2 次运行）")
    }

    func testAccountRun401ExpiresAndThrowsChinese() async throws {
        var expiredRevision: Int?
        let account = makeAccount(revision: 2, onExpired: { expiredRevision = $0 })
        ReplayURLProtocol.enqueue(.init(body: Data(#"{"versions":[{"id":9,"version":"2.0"}]}"#.utf8)))
        ReplayURLProtocol.enqueue(.init(status: 401, body: Data("{}".utf8)))
        do {
            _ = try await makeTransport(accountSession: account).run(workflowId: "28188", input: [:], credential: accountCredential())
            XCTFail("账号路径 401 必须抛访问错误")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .access(.accountExpired))
            XCTAssertEqual(error.description, "Alpha 登录已过期，请重新登录。")
        }
        XCTAssertFalse(account.signedIn)
        XCTAssertEqual(expiredRevision, 2)
    }

    func testAccountRunAccessDeniedThrowsChinese() async throws {
        ReplayURLProtocol.enqueue(.init(status: 403, body: Data("{}".utf8)))
        do {
            _ = try await makeTransport(accountSession: makeAccount()).run(workflowId: "28188", input: [:], credential: accountCredential())
            XCTFail("访问被拒必须报错")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .access(.accountDenied))
            XCTAssertEqual(error.description, "当前 Alpha 账号没有此工作流的访问权限。")
        }
    }

    func testAccountDownloadFollowsValidatedRedirect() async throws {
        ReplayURLProtocol.enqueue(.init(status: 302, headers: ["Location": "https://cdn.example/files/f-1"]))
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "image/png"], body: Data([7, 7, 7])))
        let (data, mime) = try await makeTransport(accountSession: makeAccount())
            .download(fileId: "f-1", workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(Array(data), [7, 7, 7])
        XCTAssertEqual(mime, "image/png")
        XCTAssertEqual(ReplayURLProtocol.requests.count, 2)
        XCTAssertEqual(ReplayURLProtocol.requests[0].url,
                       "https://alpha.test/webapi/app/workflows/28188/files?webapp=true&id=f-1")
        let follow = ReplayURLProtocol.requests[1]
        XCTAssertEqual(follow.url, "https://cdn.example/files/f-1")
        XCTAssertNil(follow.headers["Cookie"], "重定向跟随不得携带会话（fetchFor 的裸 GET）")
        XCTAssertNil(follow.headers["Authorization"])
    }

    func testAccountDownloadRejectsUnsafeRedirect() async throws {
        ReplayURLProtocol.enqueue(.init(status: 302, headers: ["Location": "https://user:pass@evil.example/f"]))
        do {
            _ = try await makeTransport(accountSession: makeAccount())
                .download(fileId: "f-1", workflowId: "28188", credential: accountCredential())
            XCTFail("携带用户名密码的重定向目标必须拒绝")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .access(.unreachable))
        }
    }

    func testAccountDownloadRequiresWorkflowId() async throws {
        do {
            _ = try await makeTransport(accountSession: makeAccount())
                .download(fileId: "f-1", workflowId: nil, credential: accountCredential())
            XCTFail("账号路径缺少工作流 id 必须拒绝")
        } catch let error as AlphaTransportError {
            XCTAssertEqual(error, .access(.accountDenied))
        }
        XCTAssertTrue(ReplayURLProtocol.requests.isEmpty)
    }

    func testStaleAccountCredentialTreatedAsExpired() async throws {
        let account = makeAccount()
        account.update(session: "new-session.value", revision: 2)
        // 旧快照（revision 1 的会话串）不再 active → accountExpired，且不发请求
        let status = await makeTransport(accountSession: account).access(workflowId: "28188", credential: accountCredential())
        XCTAssertEqual(status, .accountExpired)
        XCTAssertTrue(ReplayURLProtocol.requests.isEmpty)
    }
}
