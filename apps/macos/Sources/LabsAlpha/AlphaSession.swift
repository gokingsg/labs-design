import Foundation

/// 账号会话状态，照搬 node-canvas `server/alpha-session.js` 的 `createAlphaSession`：
/// - `update` 只接受 revision 不回退的快照，会话值须过 cookie 字符校验，非法视为空；
/// - 任何账号请求收到 401 即 `expire`（仅当快照仍是当前值），并触发 `onExpired` 回调；
/// - 访问检查结果按工作流缓存 15 秒（`check`），会话更新时清空。
///
/// 会话原文只存 Keychain（`KeychainCredentialStore.storeSession`，D3）；本对象只持有内存态。
/// 网络部分由 `URLSessionAlphaTransport` 携带本对象完成（对应 alpha-session.js 的 `request/fetchFor`）。
public final class AlphaSession: @unchecked Sendable {
    /// 一次登录快照：revision 单调递增，过期判定以「快照仍是当前值」为准（`active`）。
    public struct Snapshot: Equatable, Sendable {
        public var session: String?
        public var revision: Int
    }

    /// 账号路径的访问检查结果（`resolveAccess`）：accepted 携带最新已发布版本号。
    public struct ResolvedAccess: Equatable, Sendable {
        public var status: AlphaAccessStatus
        public var version: String?
        public init(status: AlphaAccessStatus, version: String? = nil) { self.status = status; self.version = version }
    }

    public static let cookiePattern = #"^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,16384}$"#
    public static let workflowPattern = #"^\d{1,12}$"#
    /// 访问检查缓存时长，对应 alpha-session.js 的 `Date.now()+15000`。
    public static let accessCacheTTL: TimeInterval = 15

    private let lock = NSLock()
    private var snapshot: Snapshot
    private var accessCache: [String: (until: Date, value: ResolvedAccess)] = [:]
    private let onExpired: (Int) -> Void

    public init(session: String? = nil, revision: Int = 0, onExpired: @escaping (Int) -> Void = { _ in }) {
        self.snapshot = Snapshot(session: Self.validCookie(session) ? session : nil, revision: revision)
        self.onExpired = onExpired
    }

    public static func validCookie(_ value: String?) -> Bool {
        guard let value else { return false }
        return value.range(of: cookiePattern, options: .regularExpression) != nil
    }

    public static func validWorkflow(_ value: String) -> Bool {
        value.range(of: workflowPattern, options: .regularExpression) != nil
    }

    /// 对应 alpha-session.js `update`：revision 非法或回退则忽略；会话未过校验视为 nil；快照变化时清空访问缓存。
    public func update(session: String?, revision: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard revision >= snapshot.revision else { return }
        let next = Self.validCookie(session) ? session : nil
        if revision == snapshot.revision, next == snapshot.session { return }
        snapshot = Snapshot(session: next, revision: revision)
        accessCache.removeAll()
    }

    public var current: Snapshot { lock.lock(); defer { lock.unlock() }; return snapshot }

    public var signedIn: Bool { current.session != nil }

    /// 对应 alpha-session.js `active`：快照仍是当前值才可用。
    public func isActive(_ candidate: Snapshot) -> Bool {
        let now = current
        return now.session != nil && now.revision == candidate.revision && now.session == candidate.session
    }

    /// 对应 alpha-session.js `expire`：仅当快照仍是当前值时置空并回调（防旧请求的 401 误杀新登录）。
    public func expire(_ candidate: Snapshot) {
        lock.lock()
        let now = snapshot
        guard now.session != nil, now.revision == candidate.revision, now.session == candidate.session else {
            lock.unlock()
            return
        }
        snapshot = Snapshot(session: nil, revision: candidate.revision)
        accessCache.removeAll()
        lock.unlock()
        onExpired(candidate.revision)
    }

    /// 访问检查缓存读取（对应 `check` 的缓存命中分支）。
    public func cachedAccess(workflowId: String, now: Date = Date()) -> ResolvedAccess? {
        lock.lock()
        defer { lock.unlock() }
        guard let item = accessCache[workflowId], item.until > now else { return nil }
        return item.value
    }

    public func cacheAccess(workflowId: String, value: ResolvedAccess, now: Date = Date()) {
        lock.lock()
        accessCache[workflowId] = (now.addingTimeInterval(Self.accessCacheTTL), value)
        lock.unlock()
    }
}
