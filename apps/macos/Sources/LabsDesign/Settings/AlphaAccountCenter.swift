import AppKit
import Foundation
import LabsAlpha
import LabsGraphCore

/// Alpha 账号中心：设置「账号」页、「我的账号」页与画布入口共用的视图模型（不写两份逻辑）。
/// 登录流程在 `AlphaLogin`（LabsAlpha，网络代码不进 UI 层）；本类只编排：
/// 登录状态转发、可用性检查（后台任务，不阻塞 UI）、授权配置导入。
///
/// 生产实例 `shared` 接真实 Keychain 与传输层；测试进程内 `shared` 自动降级为惰性实例
/// （不触 Keychain、不发网络、不自动恢复），测试用显式构造的实例注入假件。
@MainActor
final class AlphaAccountCenter: ObservableObject {
    static let shared: AlphaAccountCenter = AlphaAccountCenter.makeShared()

    /// 登录客户端（状态机与协议照搬 alpha-login.cjs；暴露只读状态，操作走本类方法）。
    let login: AlphaLogin

    @Published private(set) var loginState: AlphaLoginState
    /// 当前检查的 Alpha 项目（4076 / 4336，对应网页版项目菜单）。
    @Published private(set) var project: String
    /// 项目 → 各角色可用性（nil 表示尚未检查）。
    @Published private(set) var availability: [String: [AlphaRoleAvailabilityItem]] = [:]
    @Published private(set) var checking = false
    @Published private(set) var importReport: AlphaEnvImport.ImportReport?
    @Published private(set) var importIssue: String?
    /// 画布「Alpha 访问」请求的 设置分页。SettingsView 的分页是它的私有 @State，PC11 scope
    /// 只允许替换「账号」分支一行；分页注入放开后由集成负责人把它接到 SettingsView。
    @Published private(set) var settingsTabRequest: String?

    private let checker: AlphaAccessChecker
    private let store: KeychainCredentialStore?
    private let inert: Bool
    private var checkTask: Task<Void, Never>?
    private var pendingCheck = false

    init(login: AlphaLogin, store: KeychainCredentialStore?, checker: AlphaAccessChecker,
         project: String = "4076", inert: Bool = false, autoRestore: Bool = false) {
        self.login = login
        self.store = store
        self.checker = checker
        self.project = project
        self.inert = inert
        self.loginState = login.state
        login.onChange = { [weak self] state in
            Task { @MainActor [weak self] in self?.applyLoginState(state) }
        }
        if autoRestore { Task { await self.restore() } }
    }

    /// 生产接线：真实 Keychain（默认 service）、系统浏览器、真实传输层，启动即恢复会话。
    static func live() -> AlphaAccountCenter {
        let store = KeychainCredentialStore()
        let login = AlphaLogin(storage: KeychainLoginStorage(store: store)) { url in
            _ = await MainActor.run { NSWorkspace.shared.open(url) }
        }
        let transport = URLSessionAlphaTransport(accountSession: login.accountSession)
        let checker = AlphaAccessChecker(credentials: store, transport: transport,
                                         session: { login.accountSession.current.session })
        return AlphaAccountCenter(login: login, store: store, checker: checker, autoRestore: true)
    }

    /// 测试进程安全网：内存存储、不发请求、不自动恢复、不触 Keychain。
    static func inert() -> AlphaAccountCenter {
        let login = AlphaLogin(storage: InertLoginStorage(), openBrowser: { _ in })
        let checker = AlphaAccessChecker(credentials: InMemoryCredentialStore(),
                                         transport: UnreachableAlphaTransport(), session: { nil })
        return AlphaAccountCenter(login: login, store: nil, checker: checker, inert: true)
    }

    private static func makeShared() -> AlphaAccountCenter {
        NSClassFromString("XCTestCase") != nil ? inert() : live()
    }

    // MARK: - 登录动作（对应 AlphaAccessDialog 的 accountAction）

    func restore() async {
        guard !inert else { return }
        _ = await login.restore()
        applyLoginState(login.state)
    }

    func signIn() {
        guard !inert else { return }
        Task { await login.login() }
    }

    func cancelSignIn() {
        guard !inert else { return }
        Task { await login.cancel() }
    }

    func signOut() {
        guard !inert else { return }
        Task { await login.logout() }
    }

    // MARK: - 可用性检查（后台任务；同一项目结果缓存到下一次登录/导入变化）

    /// 视图出现时调用：当前项目没有结果才检查，避免重复请求。
    func ensureChecked() {
        guard !inert, availability[project] == nil else { return }
        triggerCheck()
    }

    /// 「重新检查」按钮。
    func recheck() {
        guard !inert else { return }
        availability[project] = nil
        triggerCheck()
    }

    func selectProject(_ id: String) {
        guard id != project else { return }
        project = id
        ensureChecked()
    }

    private func triggerCheck() {
        guard !inert else { return }
        if checkTask != nil {
            // 正在检查时又有变化（如登录状态翻转）：完成后重查一次，保证结果落在最新状态上。
            pendingCheck = true
            return
        }
        checking = true
        let project = self.project
        checkTask = Task { [weak self] in
            guard let self else { return }
            let items = await self.checker.check(project: project)
            self.availability[project] = items
            self.checkTask = nil
            self.checking = false
            if self.pendingCheck {
                self.pendingCheck = false
                self.availability[project] = nil
                self.triggerCheck()
            }
        }
    }

    // MARK: - 导入授权配置（D3：一次性写入 Keychain，不保留明文副本）

    func importConfiguration(text: String) {
        guard let store else {
            importReport = nil
            importIssue = "当前环境不支持导入。"
            return
        }
        do {
            let report = try AlphaEnvImport.import(text, into: store)
            importReport = report
            importIssue = nil
            availability = [:]
            triggerCheck()
        } catch let error as AlphaEnvImport.ImportError {
            importReport = nil
            importIssue = error.description
        } catch let error as KeychainError {
            importReport = nil
            importIssue = error.description
        } catch {
            importReport = nil
            importIssue = "授权配置导入失败。"
        }
    }

    // MARK: - 设置跳转请求

    func requestAccountTab() { settingsTabRequest = "账号" }
    /// SettingsView 切到请求的分页后清除请求（集成接线，2026-12-08）。
    func clearTabRequest() { settingsTabRequest = nil }

    // MARK: - 登录状态联动

    private func applyLoginState(_ state: AlphaLoginState) {
        guard state != loginState else { return }
        loginState = state
        // 账号路径凭证随登录变化：旧结果作废并后台重查（对应网页版对话框的状态联动）。
        availability = [:]
        if state.status == .signedIn || state.status == .signedOut {
            triggerCheck()
        }
    }
}

/// 惰性实例的内存存储（不碰 Keychain）。
private struct InertLoginStorage: AlphaLoginStorage {
    func read() throws -> String? { nil }
    func write(_ session: String) throws {}
    func clear() throws {}
}

/// 惰性实例的传输占位（never 被调用；不可用状态兜底，绝不上网）。
private struct UnreachableAlphaTransport: AlphaTransport {
    func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult {
        AlphaRunResult(status: .aborted, errorMessage: AlphaTransportError.network.description, mock: false)
    }
    func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> {
        AsyncThrowingStream { $0.finish(throwing: AlphaTransportError.network) }
    }
    func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String {
        throw AlphaTransportError.network
    }
    func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
        throw AlphaTransportError.network
    }
    func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus { .unreachable }
}
