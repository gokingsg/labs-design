import Foundation
import LabsGraphCore

/// 经 Alpha 使用托管的 Google 授权。客户端从不向 Google 发送请求，也不提取 Google 令牌。
public struct AlphaGoogleClient: Sendable {
    public static let requiredScopes = [
        "https://www.googleapis.com/auth/calendar.events.readonly",
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
    ]

    private let base: URL
    private let session: URLSession
    private let transport: (any AlphaTransport)?
    public let accountSession: AlphaSession

    public init(accountSession: AlphaSession, base: URL = URL(string: "https://ai.insea.io")!,
                session: URLSession? = nil, transport: (any AlphaTransport)? = nil) {
        self.base = base
        self.accountSession = accountSession
        self.transport = transport
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 65
        self.session = session ?? URLSession(configuration: config, delegate: GoogleNoRedirect(), delegateQueue: nil)
    }

    public var authorizationURL: URL {
        url("/userauth/launch?provider=google&grant_type=2&scopes=\(Self.encode(Self.requiredScopes.joined(separator: " ")))&show_close=true")
    }

    public func connection(account: AlphaSession.Snapshot) async throws -> AlphaGoogleConnection {
        let (data, status) = try await request("/webapi/auth/connection?provider=google", account: account)
        if status == 404 { return .init(disconnected: ()) }
        try check(status)
        struct Reply: Decodable { let userOAuth: AlphaGoogleConnection }
        return try decode(Reply.self, data).userOAuth
    }

    /// 用单调时钟给整个轮询（包括进行中的请求）设上限；取消时停止网络与睡眠。
    public func waitForAuthorization(account: AlphaSession.Snapshot, interval: Duration = .seconds(5),
                                     timeout: Duration = .seconds(180)) async throws -> AlphaGoogleConnection {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        return try await withThrowingTaskGroup(of: AlphaGoogleConnection.self) { group in
            group.addTask {
                while true {
                    try await clock.sleep(for: interval)
                    guard clock.now < deadline else { throw AlphaGoogleError.authorizationTimedOut }
                    let state = try await connection(account: account)
                    guard clock.now < deadline else { throw AlphaGoogleError.authorizationTimedOut }
                    if state.hasCalendarScopes { return state }
                }
            }
            group.addTask {
                try await clock.sleep(until: deadline)
                throw AlphaGoogleError.authorizationTimedOut
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            try Task.checkCancellation()
            return result
        }
    }

    public func calendars(account: AlphaSession.Snapshot) async throws -> [AlphaGoogleCalendar] {
        let (data, status) = try await request("/webapi/event-trigger-provider/google/calendars", account: account)
        if status == 400 {
            let body = try? JSONValue.parse(data)
            let message = body?["error"]?["message"]?.stringValue ?? body?["error"]?.stringValue ?? body?["message"]?.stringValue
                ?? String(data: data, encoding: .utf8)
            if message?.contains("Google account not connected") == true { throw AlphaGoogleError.notConnected }
        }
        try check(status)
        struct Reply: Decodable { let calendars: [AlphaGoogleCalendar] }
        var ids = Set<String>()
        let unique = try decode(Reply.self, data).calendars.filter { !$0.id.isEmpty && ids.insert($0.id).inserted }
        // 主日历在前，其次可读日程的日历，最后仅忙闲；同组保持 Alpha 返回的顺序。
        func rank(_ calendar: AlphaGoogleCalendar) -> Int { calendar.primary ? 0 : (calendar.canReadEvents ? 1 : 2) }
        return unique.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// 仅由用户明确确认后调用。Alpha 的同意按次放行正在等待的那次运行；`remember` 对应 Alpha 网站同意框里
    /// 默认勾选的「以后自动允许」（`autoApprove`）。不记住时，此后每次运行都会再次要求同意。
    public func approveConsent(_ id: Int, remember: Bool, account: AlphaSession.Snapshot) async throws {
        guard id > 0 else { throw AlphaGoogleError.invalidResponse }
        struct Approval: Encodable { let action = "approve"; let consentID: Int; let autoApprove: Bool }
        let body = try JSONEncoder().encode(Approval(consentID: id, autoApprove: remember))
        let (_, status) = try await request("/webapi/auth/consent", account: account, body: body)
        try check(status)
    }

    public func events(workflowId: String, calendar: AlphaGoogleCalendar, from: Date, until: Date,
                       timeZone: TimeZone = .current, account: AlphaSession.Snapshot) async throws -> AlphaGoogleEvents {
        try validate(account)
        guard let cookie = account.session else { throw AlphaGoogleError.accountExpired }
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        let input: [String: JSONValue] = [
            "time_min": .string(formatter.string(from: from)), "time_max": .string(formatter.string(from: until)),
            "calendar_id": .string(calendar.primary ? "primary" : Self.encode(calendar.id)),
            "time_zone": .string(timeZone.identifier)
        ]
        // 原传输的运行 401 针对其当前会话失效。把它绑定到本次快照，旧请求不能误注销新登录。
        let boundAccount = AlphaSession(session: cookie, revision: account.revision) { _ in
            accountSession.expire(account)
        }
        var live = URLSessionAlphaTransport(base: base, session: session, accountSession: boundAccount)
        live.runTimeout = 60
        do {
            let stream = (transport ?? live).runStream(workflowId: workflowId, input: input, credential: .account(session: cookie))
            for try await frame in stream {
                // 按事件名先过滤。尤其不访问 node.completed 的 data，不把原始帧传给任何调用方。
                guard frame.name == "workflow.completed" || frame.name.hasPrefix("auth.") else { continue }
                try validate(account)
                switch frame.name {
                case "auth.consent": continue // 已按用户先前的「以后自动允许」放行，运行继续。
                case "auth.init": throw AlphaGoogleError.authorizationRequired
                case "auth.consent.required":
                    guard let raw = frame.data["consent_id"]?.doubleValue, let id = Int(exactly: raw), id > 0 else {
                        throw AlphaGoogleError.invalidResponse
                    }
                    throw AlphaGoogleError.consentRequired(id)
                case "workflow.completed":
                    return try completed(frame, calendarId: calendar.id)
                default: throw AlphaGoogleError.workflowFailed
                }
            }
            try validate(account)
            throw AlphaGoogleError.workflowFailed
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if let failure = error as? AlphaGoogleError { throw failure }
            switch error as? AlphaTransportError {
            case .access(.accountExpired), .http(401, _):
                accountSession.expire(account)
                throw AlphaGoogleError.accountExpired
            case .access(.unreachable), .network: throw AlphaGoogleError.network
            case .access: throw AlphaGoogleError.workflowAccess
            case .timeout: throw AlphaGoogleError.timedOut
            default: throw AlphaGoogleError.workflowFailed
            }
        }
    }

    private func completed(_ frame: AlphaStreamEvent, calendarId: String) throws -> AlphaGoogleEvents {
        let data = frame.data
        if let status = data["status"]?.stringValue, !["succeeded", "completed"].contains(status) {
            throw AlphaGoogleError.workflowFailed
        }
        if let error = data["error"], error != .null { throw AlphaGoogleError.workflowFailed }
        guard let outputs = data["outputs"]?.objectValue else { throw AlphaGoogleError.invalidResponse }
        // 工作流错误文本可能包含上游响应正文，不传播原文。
        if let error = outputs["error"], error != .null, error.stringValue != "" { throw AlphaGoogleError.workflowFailed }
        guard let events = outputs["events"], events.arrayValue != nil else { throw AlphaGoogleError.invalidResponse }
        let decoded = try decode([AlphaGoogleEvent].self, JSONEncoder().encode(events))
        guard decoded.allSatisfy({ !$0.eventId.isEmpty }) else { throw AlphaGoogleError.invalidResponse }
        return .init(events: decoded.map { var event = $0; event.calendarId = calendarId; return event }, mock: frame.mock)
    }

    private func request(_ path: String, account: AlphaSession.Snapshot, body: Data? = nil) async throws -> (Data, Int) {
        try validate(account)
        var request = URLRequest(url: url(path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        request.setValue("session=\(account.session ?? "")", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: request, delegate: GoogleNoRedirect())
            try validate(account)
            guard let http = response as? HTTPURLResponse else { throw AlphaGoogleError.invalidResponse }
            if http.statusCode == 401 {
                accountSession.expire(account)
                throw AlphaGoogleError.accountExpired
            }
            return (data, http.statusCode)
        } catch let failure as AlphaGoogleError { throw failure }
        catch {
            if error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw AlphaGoogleError.timedOut }
            throw AlphaGoogleError.network
        }
    }

    private func validate(_ account: AlphaSession.Snapshot) throws {
        try Task.checkCancellation()
        guard accountSession.isActive(account) else { throw AlphaGoogleError.accountExpired }
    }

    private func check(_ status: Int) throws {
        guard (200..<300).contains(status) else { throw AlphaGoogleError.requestFailed(status) }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw AlphaGoogleError.invalidResponse }
    }

    private func url(_ path: String) -> URL { URL(string: path, relativeTo: base)!.absoluteURL }

    private static func encode(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}

private final class GoogleNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
