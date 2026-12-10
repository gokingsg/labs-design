import AppKit
import Combine
import LabsAlpha
import LabsCalendarCore

@MainActor
final class GoogleCalendarSync: ObservableObject {
    enum Status: Equatable {
        case signedOut, unchecked, checking, ready, unconfigured, disconnected, missingScopes, authorizing
        case consentRequired, consentCancelled, syncing, synced(String), failed(String)

        var title: String {
            switch self {
            case .synced(let time): return "\(time) 已同步"
            default: return short
            }
        }

        /// 顶栏用的短状态；面板里的 `title` 另带同步时间。
        var short: String {
            switch self {
            case .signedOut: return "未登录"
            case .unchecked: return "未检查"
            case .checking: return "检查中"
            case .ready: return "已连接"
            case .unconfigured: return "未配置"
            case .disconnected: return "未连接"
            case .missingScopes: return "需要授权"
            case .authorizing: return "授权中"
            case .consentRequired: return "待允许"
            case .consentCancelled: return "已取消"
            case .syncing: return "同步中"
            case .synced: return "已同步"
            case .failed: return "同步失败"
            }
        }
    }

    static let shared: GoogleCalendarSync = {
        let center = AlphaAccountCenter.shared
        let client = AlphaGoogleClient(accountSession: center.login.accountSession)
        let sync = GoogleCalendarSync(client: client, cache: CanvasDataDirectory.live.map(GoogleCalendarCache.init),
                                      workflowId: { CalendarServices.googleEventsWorkflowId },
                                      openBrowser: { NSWorkspace.shared.open($0) })
        sync.bindExternalEvents()
        sync.accountObserver = center.$loginState.sink { [weak sync] _ in sync?.accountChanged() }
        sync.warmUp()
        return sync
    }()

    @Published private(set) var status: Status
    @Published private(set) var connection: AlphaGoogleConnection?
    @Published private(set) var calendars: [AlphaGoogleCalendar] = []
    @Published private(set) var selected = Set<String>()
    @Published private(set) var visibleEvents: [ExternalCalendarEvent] = []

    var busy: Bool { [.checking, .authorizing, .syncing].contains(status) }
    var canConnect: Bool { status != .signedOut && status != .consentRequired && !busy }
    var canSync: Bool { canConnect && workflowId() != nil }

    private let client: AlphaGoogleClient
    private let worker: GoogleCalendarWorker
    private let workflowId: () -> String?
    private let openBrowser: (URL) -> Bool
    private let now: @Sendable () -> Date
    private let timeZone: () -> TimeZone
    private let pollInterval: Duration
    private let pollTimeout: Duration
    private var observedRevision: Int?
    private var consentID: Int?
    /// 同意时是否「以后自动允许」。默认开启，与 Alpha 网站同意框一致；由用户在面板里改。
    @Published var rememberConsent = true
    private var suppressAutomatic = false
    private var lastAttempt: Date?
    private var snapshot = GoogleCalendarCache.Snapshot()
    private var operation: Task<Void, Never>?
    private var periodic: Task<Void, Never>?
    private var accountObserver: AnyCancellable?
    private var foregroundObserver: AnyCancellable?
    private var calendarVisited = false
    private var settingsVisited = false

    init(client: AlphaGoogleClient, cache: GoogleCalendarCache?, workflowId: @escaping () -> String?,
         openBrowser: @escaping (URL) -> Bool, now: @escaping @Sendable () -> Date = { Date() },
         timeZone: @escaping () -> TimeZone = { .current }, pollInterval: Duration = .seconds(5),
         pollTimeout: Duration = .seconds(180)) {
        self.client = client
        worker = GoogleCalendarWorker(client: client, cache: cache)
        self.workflowId = workflowId; self.openBrowser = openBrowser; self.now = now; self.timeZone = timeZone
        self.pollInterval = pollInterval; self.pollTimeout = pollTimeout
        let account = client.accountSession.current
        observedRevision = account.session == nil ? nil : account.revision
        status = account.session == nil ? .signedOut : .unchecked
    }

    func bindExternalEvents() {
        CalendarServices.externalEvents = { [weak self] in self?.visibleEvents ?? [] }
    }

    /// 启动预热：只取日历列表（以主日历 ID 确认是同一个 Google 账号）并显示该账号的缓存，不运行工作流。
    /// 这样重启后进入日历立即有上次的会议，随后的自动同步再刷新。失败不提示，进入日历时按正常流程同步并报告。
    func warmUp() {
        guard status == .unchecked, operation == nil, client.accountSession.current.session != nil else { return }
        start(.checking) { account in
            do {
                let calendars = try await self.client.calendars(account: account)
                let cached = try await self.worker.load(calendars: calendars, account: account)
                try self.validate(account)
                self.calendars = calendars
                self.publish(cached)
                self.status = self.workflowId() == nil ? .unconfigured : .ready
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                self.status = .unchecked
            }
        }
    }

    func calendarAppeared() {
        calendarVisited = true
        automaticSync(after: 5 * 60)
        guard periodic == nil else { return }
        foregroundObserver = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.automaticSync(after: 15 * 60) }
        periodic = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15 * 60)) } catch { return }
                guard let self else { return }
                if NSApp?.isActive == true { self.automaticSync(after: 15 * 60) }
            }
        }
    }

    func checkConnection() {
        settingsVisited = true
        guard status == .unchecked || status == .signedOut else { return }
        start(.checking) { account in
            guard try await self.readConnection(account) else { return }
            self.status = self.workflowId() == nil ? .unconfigured : .ready
        }
    }

    func connect() {
        guard canConnect else { return }
        start(.authorizing) { account in
            guard self.openBrowser(self.client.authorizationURL) else {
                self.status = .failed("无法打开系统浏览器，请重试。")
                return
            }
            self.connection = try await self.client.waitForAuthorization(account: account, interval: self.pollInterval, timeout: self.pollTimeout)
            self.suppressAutomatic = false
            if self.calendarVisited { try await self.runSync(account: account) }
            else { self.status = self.workflowId() == nil ? .unconfigured : .ready }
        }
    }

    func cancelAuthorization() {
        guard status == .authorizing else { return }
        operation?.cancel(); operation = nil
        status = .failed("已取消等待 Google 授权。")
    }

    func syncNow() {
        guard status != .consentRequired else { return }
        start(.syncing) { account in try await self.runSync(account: account) }
    }

    func allowConsent() {
        guard status == .consentRequired, let id = consentID,
              client.accountSession.current.revision == observedRevision else { return }
        consentID = nil
        start(.syncing) { account in
            try await self.client.approveConsent(id, remember: self.rememberConsent, account: account)
            try await self.runSync(account: account)
        }
    }

    func cancelConsent() {
        guard status == .consentRequired else { return }
        consentID = nil
        suppressAutomatic = true
        status = .consentCancelled
    }

    func setSelected(_ id: String, _ value: Bool) {
        guard !busy, status != .consentRequired, calendars.contains(where: { $0.id == id && $0.canReadEvents }),
              let index = snapshot.calendars.firstIndex(where: { $0.id == id }),
              snapshot.calendars[index].selected != value else { return }
        var selection = snapshot.calendars
        selection[index].selected = value
        let prior = status
        start(.syncing) { account in
            let loaded = try await self.worker.select(selection, calendars: self.calendars, account: account)
            try self.validate(account)
            self.publish(loaded)
            // 取消选择即时删除；新增日历不暗中重启被拒绝的运行，由用户点「立即同步」。
            self.status = prior
        }
    }

    func waitForOperation() async { await operation?.value }

    private func automaticSync(after interval: TimeInterval) {
        guard calendarVisited, !suppressAutomatic, status != .consentRequired,
              lastAttempt.map({ now().timeIntervalSince($0) >= interval }) ?? true else { return }
        syncNow()
    }

    private func start(_ initial: Status, work: @escaping (AlphaSession.Snapshot) async throws -> Void) {
        guard operation == nil else { return }
        let account = client.accountSession.current
        guard account.session != nil else { status = .signedOut; return }
        // 登录状态通知可能尚在队列中。不能在另一个会话上继续使用原日历选择或旧同意。
        guard observedRevision == account.revision else { accountChanged(); return }
        status = initial
        operation = Task {
            defer {
                if !Task.isCancelled {
                    operation = nil
                    // 设置的连接检查和日历首次出现可能重叠，检查结束后补上首次同步。
                    // 预热失败（回到 unchecked）时也补上，让错误经正常同步流程报告。
                    if status == .ready || status == .unchecked, calendarVisited, lastAttempt == nil { automaticSync(after: 0) }
                }
            }
            do { try await work(account) }
            catch {
                guard !Task.isCancelled, observedRevision == account.revision else { return }
                handle(error)
            }
        }
    }

    private func validate(_ account: AlphaSession.Snapshot) throws {
        try Task.checkCancellation()
        guard client.accountSession.isActive(account) else { throw AlphaGoogleError.accountExpired }
    }

    private func readConnection(_ account: AlphaSession.Snapshot) async throws -> Bool {
        let state = try await client.connection(account: account)
        try validate(account)
        connection = state
        guard state.isConnected else { hideEvents(); status = .disconnected; return false }
        guard state.hasCalendarScopes else { hideEvents(); status = .missingScopes; return false }
        return true
    }

    private func runSync(account: AlphaSession.Snapshot) async throws {
        status = .syncing
        lastAttempt = now()
        guard try await readConnection(account) else { return }
        guard let workflow = workflowId() else { status = .unconfigured; return }
        let calendars = try await client.calendars(account: account)
        let cached = try await worker.load(calendars: calendars, account: account)
        try validate(account)
        self.calendars = calendars
        publish(cached)
        let window = GoogleSyncWindow(now: now(), timeZone: timeZone())
        let result = try await worker.sync(workflowId: workflow, snapshot: cached.snapshot, calendars: calendars,
                                           window: window, timestamp: now, account: account)
        try validate(account)
        publish(result)
        suppressAutomatic = false
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = window.timeZone
        formatter.dateFormat = "HH:mm"
        status = .synced(formatter.string(from: now()))
    }

    private func publish(_ loaded: GoogleCalendarWorker.Loaded) {
        snapshot = loaded.snapshot
        selected = Set(snapshot.calendars.filter(\.selected).map(\.id))
        if visibleEvents != loaded.visible { visibleEvents = loaded.visible }
    }

    private func hideEvents() {
        calendars = []; selected = []; snapshot = .init()
        if !visibleEvents.isEmpty { visibleEvents = [] }
    }

    private func accountChanged() {
        let account = client.accountSession.current
        let revision = account.session == nil ? nil : account.revision
        guard observedRevision != revision else { return }
        operation?.cancel(); operation = nil
        observedRevision = revision; lastAttempt = nil; consentID = nil; suppressAutomatic = false
        connection = nil; hideEvents()
        status = revision == nil ? .signedOut : .unchecked
        if revision != nil {
            if calendarVisited { automaticSync(after: 0) }
            else if settingsVisited { checkConnection() }
            else { warmUp() }
        }
    }

    private func handle(_ error: Error) {
        switch error as? AlphaGoogleError {
        case .accountExpired: connection = nil; hideEvents(); status = .signedOut
        case .notConnected: connection = nil; hideEvents(); status = .disconnected
        case .authorizationRequired: hideEvents(); suppressAutomatic = true; status = .missingScopes
        case .consentRequired(let id): consentID = id; status = .consentRequired
        default:
            status = .failed((error as? AlphaGoogleError)?.localizedDescription
                ?? (error as? CalendarStoreError)?.description ?? "无法同步 Google 日历。")
        }
    }
}
