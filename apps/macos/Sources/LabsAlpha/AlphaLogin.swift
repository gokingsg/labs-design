import Foundation
import LabsGraphCore

/// 登录流程参数，默认值照搬 `apps/desktop/src/alpha/alpha-login.cjs`：
/// 轮询间隔 1.5 s、总超时 180 s、单请求 12 s。测试用小值注入。
public struct AlphaLoginConfig: Sendable {
    /// 平台地址（对应源常量 `ALPHA`，去掉结尾斜杠）。
    public var base: URL
    public var pollInterval: TimeInterval
    public var timeout: TimeInterval
    public var requestTimeout: TimeInterval

    public init(base: URL = URL(string: "https://ai.insea.io")!,
                pollInterval: TimeInterval = 1.5,
                timeout: TimeInterval = 180,
                requestTimeout: TimeInterval = 12) {
        var baseString = base.absoluteString
        while baseString.hasSuffix("/") { baseString.removeLast() }
        self.base = URL(string: baseString)!
        self.pollInterval = pollInterval
        self.timeout = timeout
        self.requestTimeout = requestTimeout
    }
}

/// 状态机，照搬源 `state.status`：restoring / signedOut / waiting / signedIn / signingOut。
public enum AlphaLoginStatus: String, Equatable, Sendable {
    case restoring, signedOut, waiting, signedIn, signingOut
}

/// 问题码。前五个与 `unavailable` 照搬源（PC11 卡列出的 expired / restoreFailed / timeout /
/// sessionOnly / clearFailed 之外，源还会产生 unavailable）；accessDenied 对应源
/// `post` 收到 HTTP 403 时的 `failure('accessDenied')`。
public enum AlphaLoginIssue: String, Equatable, Sendable, CaseIterable {
    case expired, restoreFailed, timeout, sessionOnly, clearFailed, unavailable, accessDenied
}

/// 问题码中文说明。前五条与 unavailable 逐字取自 `AlphaAccessDialog.jsx` 的 `accountIssues`；
/// accessDenied 源界面没有文案（对话框不显示），此处补齐以便原生端展示。
public enum AlphaLoginCopy {
    public static func message(for issue: AlphaLoginIssue) -> String {
        switch issue {
        case .timeout: return "登录超时，请重试。"
        case .expired: return "Alpha 登录已过期，请重新登录。"
        case .unavailable: return "无法登录 Alpha，请检查网络后重试。"
        case .restoreFailed: return "无法恢复已保存的登录状态，请重新登录。"
        case .clearFailed: return "无法移除已保存的会话，请重试退出登录。"
        case .sessionOnly: return "本次登录已生效。macOS 安全存储未能保存会话。"
        case .accessDenied: return "平台拒绝了本次登录，请确认账号权限后重试。"
        }
    }
}

public struct AlphaLoginProfile: Equatable, Sendable {
    public var name: String
    public init(name: String) { self.name = name }
}

public struct AlphaLoginState: Equatable, Sendable {
    public var status: AlphaLoginStatus
    public var profile: AlphaLoginProfile?
    public var issue: AlphaLoginIssue?
    public init(status: AlphaLoginStatus, profile: AlphaLoginProfile? = nil, issue: AlphaLoginIssue? = nil) {
        self.status = status; self.profile = profile; self.issue = issue
    }
}

/// 会话持久化。生产实现写入 Keychain（`KeychainLoginStorage`，D3：会话只进 Keychain，
/// 不得写 `.env` / UserDefaults / 文件）；测试用内存实现。
public protocol AlphaLoginStorage: Sendable {
    func read() throws -> String?
    func write(_ session: String) throws
    func clear() throws
}

public struct KeychainLoginStorage: AlphaLoginStorage {
    private let store: KeychainCredentialStore
    public init(store: KeychainCredentialStore) { self.store = store }
    public func read() throws -> String? { store.session() }
    public func write(_ session: String) throws { try store.storeSession(session) }
    public func clear() throws {
        store.deleteSession()
        // PC04 的删除不返回错误；删除后回读确认（只读本服务自己的条目），残留视为清除失败。
        if store.session() != nil { throw KeychainError(status: errSecInvalidOwnerEdit, operation: "清除会话") }
    }
}

/// 账号登录流程客户端，逐函数照搬 `apps/desktop/src/alpha/alpha-login.cjs` 的 `createAlphaLogin`：
/// `POST /webapi/signin/session` 取 `{token, oneTimeToken}` → 打开浏览器
/// `/webapi/seaauth/login?token=<oneTimeToken>` → 轮询 `POST /webapi/signin/session/poll`
/// （`AUTHENTICATING` 继续、`AUTHENTICATED` 时从 `Set-Cookie` 取 `session=`）→ 写 Keychain。
/// 恢复：`GET /webapi/profile`（cookie `session=`）200 有效、401/403 视为过期并清除。
/// 退出：只取消进行中的登录并清本地 Keychain，不调用服务端接口。
///
/// 与源的已知差异（均不影响协议语义，见 docs/evidence/PC11/验收.md 对照表）：
/// - 源 `onChange(state, snapshot)` 把会话快照交给桌面进程转发；原生端改为在状态变化时
///   直接写入共用的 `AlphaSession`（对应源桌面端 `alpha-login:update` 转发给 alphaAccount）。
/// - 源 `redirect:'error'`；URLSession 无逐请求开关，默认实例挂拒绝重定向的 delegate，
///   注入的测试会话不受影响。
/// - 打开浏览器的动作是注入闭包（对应源 `openBrowser`），本类型不接触 NSWorkspace。
public final class AlphaLogin: @unchecked Sendable {
    /// 打开浏览器（注入）。测试里只记录 URL，不真的打开。
    public typealias OpenBrowser = @Sendable (URL) async -> Void

    public let config: AlphaLoginConfig
    /// PC04 账号会话，与传输层共用；登录/退出/失效都会同步到这里。
    public let accountSession: AlphaSession
    private let storage: AlphaLoginStorage
    private let urlSession: URLSession
    private let openBrowser: OpenBrowser
    private let expiredRelay = ExpiredRelay()
    private let lock = NSLock()
    private var current: AlphaLoginState
    private var sessionValue: String?
    private var revision: Int = 0
    private var attempt: Attempt?
    private var operation: Task<AlphaLoginState, Never>?
    private var changeHandler: (AlphaLoginState) -> Void

    public init(config: AlphaLoginConfig = AlphaLoginConfig(),
                storage: AlphaLoginStorage,
                session: URLSession? = nil,
                openBrowser: @escaping OpenBrowser,
                onChange: @escaping (AlphaLoginState) -> Void = { _ in }) {
        self.config = config
        self.storage = storage
        self.openBrowser = openBrowser
        self.changeHandler = onChange
        self.current = AlphaLoginState(status: .restoring)
        if let session {
            self.urlSession = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = config.requestTimeout
            self.urlSession = URLSession(configuration: configuration,
                                         delegate: AlphaLoginNoRedirectDelegate(), delegateQueue: nil)
        }
        // 失效回调经 relay 转发：init 期间不能捕获 self，先建 relay 再回补 handler。
        let relay = expiredRelay
        self.accountSession = AlphaSession(onExpired: { observed in relay.handle(observed) })
        relay.handle = { [weak self] observed in self?.expired(observedRevision: observed) }
    }

    /// 对应源 `state()` 与 `onChange(state, ...)`。
    public var state: AlphaLoginState { lock.withLock { current } }

    /// 状态变化回调（对应源构造参数 `onChange`）。不在锁内调用，可安全重入。
    public var onChange: (AlphaLoginState) -> Void {
        get { lock.withLock { changeHandler } }
        set { lock.withLock { changeHandler = newValue } }
    }

    // MARK: - 源：restore / login / cancel / logout / expired

    /// 启动恢复：读 Keychain 会话，`GET /webapi/profile` 验证。
    /// 401/403 → 视为过期并清除（`expired`）；其它失败 → `restoreFailed`，不清除本地会话。
    @discardableResult
    public func restore() async -> AlphaLoginState {
        do {
            guard let saved = try storage.read() else { return change(.signedOut) }
            let profile = try await profileFor(saved)
            return accept(saved, profile)
        } catch let failure as LoginFailure where failure == .expired {
            try? storage.clear()
            return change(.signedOut, nil, .expired)
        } catch {
            return change(.signedOut, nil, .restoreFailed)
        }
    }

    /// 开始登录。等待中重复调用返回同一次操作；非 signedOut 状态下调用直接返回当前状态（照搬源）。
    @discardableResult
    public func login() async -> AlphaLoginState {
        enum Begin {
            case existing(Task<AlphaLoginState, Never>)
            case current(AlphaLoginState)
            case started(Task<AlphaLoginState, Never>, (state: AlphaLoginState, snapshot: AlphaSession.Snapshot))
        }
        let begin: Begin = lock.withLock {
            if let existing = operation { return .existing(existing) }
            guard current.status == .signedOut else { return .current(current) }
            let attempt = Attempt(deadline: Date().addingTimeInterval(config.timeout))
            self.attempt = attempt
            let operation = Task<AlphaLoginState, Never> { [weak self] in
                guard let self else { return AlphaLoginState(status: .signedOut) }
                let result: AlphaLoginState
                do {
                    result = try await self.performLogin(attempt: attempt)
                } catch {
                    result = self.loginFailureState(error: error, attempt: attempt)
                }
                self.lock.withLock {
                    if self.attempt === attempt { self.attempt = nil }
                    self.operation = nil
                }
                return result
            }
            self.operation = operation
            return .started(operation, applyChange(.waiting))
        }
        switch begin {
        case .existing(let task): return await task.value
        case .current(let state): return state
        case .started(let task, let waiting):
            publish(waiting)
            return await task.value
        }
    }

    /// 取消进行中的登录（用户关闭等待）。对应源 `cancel`。
    @discardableResult
    public func cancel() async -> AlphaLoginState {
        let running: Task<AlphaLoginState, Never>? = lock.withLock {
            attempt?.cancel()
            return operation
        }
        guard let running else { return state }
        running.cancel()
        return await running.value
    }

    /// 退出登录：取消进行中的登录、清本地 Keychain 会话，不调用服务端接口（照搬源 `logout`）。
    @discardableResult
    public func logout() async -> AlphaLoginState { await logout(issue: nil) }

    @discardableResult
    func logout(issue: AlphaLoginIssue?) async -> AlphaLoginState {
        if lock.withLock({ self.attempt != nil }) { _ = await cancel() }
        lock.withLock {
            sessionValue = nil
            revision += 1
        }
        _ = change(.signingOut)
        do {
            try storage.clear()
        } catch {
            return change(.signedOut, nil, .clearFailed)
        }
        return change(.signedOut, nil, issue)
    }

    /// 运行中会话失效（PC04 `AlphaSession.onExpired` 接到这里）：快照仍是当前值时退出登录并标记过期。
    public func expired(observedRevision: Int) {
        let shouldLogout = lock.withLock { sessionValue != nil && revision == observedRevision }
        guard shouldLogout else { return }
        Task { await self.logout(issue: .expired) }
    }

    // MARK: - 登录主流程（源 login 的 operation 体）

    private func performLogin(attempt: Attempt) async throws -> AlphaLoginState {
        let (_, created) = try await post("", body: nil)
        guard let token = created["token"]?.stringValue, !token.isEmpty,
              let oneTimeToken = created["oneTimeToken"]?.stringValue, !oneTimeToken.isEmpty else {
            throw LoginFailure.unavailable
        }
        try throwIfAborted(attempt)
        await openBrowser(Self.loginURL(base: config.base, oneTimeToken: oneTimeToken))
        while true {
            try throwIfAborted(attempt)
            let (response, data) = try await post("/poll", body: ["token": .string(token)])
            if data["state"]?.stringValue == "AUTHENTICATING" {
                try await wait(config.pollInterval, attempt: attempt)
                continue
            }
            let value = data["state"]?.stringValue == "AUTHENTICATED" ? Self.sessionCookie(from: response) : nil
            guard let value else { throw LoginFailure.unavailable }
            let profile = try await profileFor(value)
            try throwIfAborted(attempt)
            var issue: AlphaLoginIssue?
            do {
                try storage.write(value)
            } catch {
                issue = .sessionOnly
            }
            if attempt.cancelled || Date() >= attempt.deadline {
                // 源：写入后才发现已取消/超时，写成功的要清回去，不留下用户已取消的会话。
                if issue == nil { try? storage.clear() }
                try throwIfAborted(attempt)
            }
            return accept(value, profile, issue)
        }
    }

    // MARK: - 源：request / post / profileFor

    private func url(_ path: String) -> URL { URL(string: "\(config.base.absoluteString)\(path)")! }

    /// 对应源 `request`：单请求 12 s 超时（注入 config.requestTimeout）。
    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = config.requestTimeout
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw LoginFailure.unavailable }
            return (data, http)
        } catch let failure as LoginFailure {
            throw failure
        } catch let urlError as URLError {
            if urlError.code == .cancelled { throw CancellationError() }
            throw LoginFailure.unavailable
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LoginFailure.unavailable
        }
    }

    /// 对应源 `post`：`POST /webapi/signin/session<route>`，403 → accessDenied，非 2xx → unavailable。
    private func post(_ route: String, body: [String: JSONValue]?) async throws -> (HTTPURLResponse, JSONValue) {
        var request = URLRequest(url: url("/webapi/signin/session" + route))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(JSONValue.object(body))
        }
        let (data, http) = try await send(request)
        if http.statusCode == 403 { throw LoginFailure.accessDenied }
        guard (200..<300).contains(http.statusCode) else { throw LoginFailure.unavailable }
        guard let json = try? JSONValue.parse(data) else { throw LoginFailure.unavailable }
        return (http, json)
    }

    /// 对应源 `profileFor`：cookie 非法或 401/403 → expired；其它非 2xx / 资料不完整 → unavailable。
    private func profileFor(_ value: String) async throws -> AlphaLoginProfile {
        guard AlphaSession.validCookie(value) else { throw LoginFailure.expired }
        var request = URLRequest(url: url("/webapi/profile"))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("session=\(value)", forHTTPHeaderField: "Cookie")
        let (data, http) = try await send(request)
        if http.statusCode == 401 || http.statusCode == 403 { throw LoginFailure.expired }
        guard (200..<300).contains(http.statusCode) else { throw LoginFailure.unavailable }
        guard let json = try? JSONValue.parse(data), let profile = json["profile"]?.objectValue,
              [profile["id"], profile["name"], profile["email"]].contains(where: Self.present) else {
            throw LoginFailure.unavailable
        }
        let name = [profile["name"]?.stringValue, profile["email"]?.stringValue]
            .compactMap { $0 }.first { !$0.isEmpty } ?? "Alpha"
        // 源 slice(0,160)
        return AlphaLoginProfile(name: String(name.prefix(160)))
    }

    private static func present(_ value: JSONValue?) -> Bool {
        guard let value, value != .null else { return false }
        if let string = value.stringValue { return !string.isEmpty }
        return true
    }

    // MARK: - 源：sessionCookie / URL 编码 / 等待

    /// 对应源 `sessionCookie`：从 `Set-Cookie` 取第一个合法 `session=` 值（过 cookie 字符校验）。
    public static func sessionCookie(from response: HTTPURLResponse) -> String? {
        let headers = response.allHeaderFields.compactMap { key, value -> String? in
            guard let name = (key as? String), name.caseInsensitiveCompare("Set-Cookie") == .orderedSame else { return nil }
            return value as? String
        }
        for header in headers {
            // URL 加载层可能把多条 Set-Cookie 合并成一行（", " 分隔）；逐个候选片段找。
            for match in header.matches(of: #/(?:^|,\s*)session=([^;]*)/#) {
                let candidate = String(match.1)
                if AlphaSession.validCookie(candidate) { return candidate }
            }
        }
        return nil
    }

    /// 对应源 `ALPHA+'/webapi/seaauth/login?token='+encodeURIComponent(oneTimeToken)`。
    public static func loginURL(base: URL, oneTimeToken: String) -> URL {
        URL(string: "\(base.absoluteString)/webapi/seaauth/login?token=\(encodeURIComponent(oneTimeToken))")!
    }

    /// 与 JS `encodeURIComponent` 等价（保留字符集 A-Z a-z 0-9 - _ . ! ~ * ' ( )，UTF-8 百分号编码）。
    public static func encodeURIComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.!~*'()"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// 对应源 `wait(pollInterval, undefined, {signal})`：取消或超时会打断等待。切片睡眠以便及时响应。
    private func wait(_ seconds: TimeInterval, attempt: Attempt) async throws {
        var remaining = seconds
        while remaining > 0 {
            try throwIfAborted(attempt)
            let slice = min(remaining, 0.05)
            try await Task.sleep(nanoseconds: UInt64(slice * 1_000_000_000))
            remaining -= slice
        }
    }

    /// 对应源 `signal.throwIfAborted()`：用户取消优先，其次总超时。
    private func throwIfAborted(_ attempt: Attempt) throws {
        if attempt.cancelled { throw LoginFailure.userCancelled }
        if Date() >= attempt.deadline { throw LoginFailure.timedOut }
    }

    // MARK: - 状态与错误（源：change / accept / snapshot）

    private enum LoginFailure: Error, Equatable {
        case expired, unavailable, accessDenied, timedOut, userCancelled
    }

    /// init 期间的失效回调转发器（`AlphaSession` 的回调不能在属性初始化时捕获 self）。
    private final class ExpiredRelay: @unchecked Sendable {
        var handle: (Int) -> Void = { _ in }
    }

    private final class Attempt: @unchecked Sendable {
        let deadline: Date
        private let lock = NSLock()
        private var cancelledFlag = false
        init(deadline: Date) { self.deadline = deadline }
        var cancelled: Bool { lock.withLock { cancelledFlag } }
        func cancel() { lock.withLock { cancelledFlag = true } }
    }

    /// 源 login 的 catch：`controller.aborted ? null : signal.aborted ? 'timeout' : 错误码或 'unavailable'`。
    private func loginFailureState(error: Error, attempt: Attempt) -> AlphaLoginState {
        let issue: AlphaLoginIssue?
        if attempt.cancelled {
            issue = nil
        } else if let failure = error as? LoginFailure {
            switch failure {
            case .userCancelled: issue = nil
            case .timedOut: issue = .timeout
            case .accessDenied: issue = .accessDenied
            case .expired: issue = .expired
            case .unavailable: issue = .unavailable
            }
        } else if error is CancellationError {
            issue = nil
        } else {
            issue = .unavailable
        }
        return change(.signedOut, nil, issue)
    }

    /// 锁内变更状态并返回快照；对应源 `change` 的状态赋值部分。
    private func applyChange(_ status: AlphaLoginStatus, _ profile: AlphaLoginProfile? = nil,
                             _ issue: AlphaLoginIssue? = nil) -> (state: AlphaLoginState, snapshot: AlphaSession.Snapshot) {
        // 调用方必须已持有锁
        let next = AlphaLoginState(status: status, profile: profile, issue: issue)
        current = next
        return (next, AlphaSession.Snapshot(session: sessionValue, revision: revision))
    }

    /// 锁外副作用：同步 AlphaSession（对应源桌面端 `alpha-login:update` 转发）并触发 onChange。
    private func publish(_ changed: (state: AlphaLoginState, snapshot: AlphaSession.Snapshot)) {
        accountSession.update(session: changed.snapshot.session, revision: changed.snapshot.revision)
        onChange(changed.state)
    }

    private func change(_ status: AlphaLoginStatus, _ profile: AlphaLoginProfile? = nil,
                        _ issue: AlphaLoginIssue? = nil) -> AlphaLoginState {
        let changed = lock.withLock { applyChange(status, profile, issue) }
        publish(changed)
        return changed.state
    }

    /// 对应源 `accept`：会话入内存、revision 递增，状态切到 signedIn。
    private func accept(_ value: String, _ profile: AlphaLoginProfile, _ issue: AlphaLoginIssue? = nil) -> AlphaLoginState {
        lock.withLock {
            sessionValue = value
            revision += 1
        }
        return change(.signedIn, profile, issue)
    }
}

/// 对应源 `redirect:'error'`：默认会话拒绝重定向（登录协议不应出现跳转）。
private final class AlphaLoginNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
