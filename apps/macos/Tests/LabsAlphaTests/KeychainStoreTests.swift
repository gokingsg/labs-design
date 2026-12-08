import XCTest
import Security
import LabsAlpha

// KeychainCredentialStore：测试用独立 service 名，每个用例前后清空自己创建的条目。
final class KeychainStoreTests: XCTestCase {
    // 每个测试类用独立 service 名，避免并行执行时互相污染
    private let service = "io.insea.labs-design.alpha.tests.keychain." + UUID().uuidString  // 每次运行唯一，多个 worktree 并发跑验收也不互相清除
    private var store: KeychainCredentialStore!

    override func setUp() {
        super.setUp()
        store = KeychainCredentialStore(service: service)
        store.removeAll()
    }

    override func tearDown() {
        store.removeAll()
        store = nil
        super.tearDown()
    }

    func testWriteReadOverwriteDelete() throws {
        try store.store(workflowId: "28188", token: "fakeToken-A-00000001", role: "canvas", project: "4336")
        let loaded = store.credential(role: "canvas", project: "4336")
        XCTAssertEqual(loaded?.workflowId, "28188")
        XCTAssertEqual(loaded?.credential, .token("fakeToken-A-00000001"))

        // 覆盖写（同键更新而非新增）
        try store.store(workflowId: "28188", token: "fakeToken-A-00000002", role: "canvas", project: "4336")
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.credential, .token("fakeToken-A-00000002"))

        store.deleteCredentials(role: "canvas", project: "4336")
        XCTAssertNil(store.credential(role: "canvas", project: "4336"))
    }

    func testDimensionsKeepProjectsAndRolesApart() throws {
        try store.store(workflowId: "28188", token: "fakeToken-B-00000001", role: "canvas", project: "4336")
        try store.store(workflowId: "28243", token: "fakeToken-B-00000002", role: "fusion", project: "4076")
        XCTAssertNil(store.credential(role: "canvas", project: "4076"), "项目维度必须隔离")
        XCTAssertNil(store.credential(role: "fusion", project: "4336"), "角色维度必须隔离")
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.workflowId, "28188")
        XCTAssertEqual(store.credential(role: "fusion", project: "4076")?.workflowId, "28243")
    }

    func testConfiguredRolesListsNamesOnly() throws {
        try store.store(workflowId: "28188", token: "fakeToken-C-00000001", role: "canvas", project: "4336")
        try store.store(workflowId: "29768", token: "fakeToken-C-00000002", role: "deck", project: "4336")
        XCTAssertEqual(store.configuredRoles(project: "4336"), ["canvas", "deck"])
        XCTAssertEqual(store.configuredRoles(project: "4076"), [])
    }

    func testRemoveAllDeletesEveryEntry() throws {
        // 多条目：两个角色（4 条）+ 会话（1 条）。macOS 上按 service 的 SecItemDelete 每次只删一条，
        // removeAll 必须循环删干净（集成审查实测旧实现残留 5 条）。
        try store.store(workflowId: "28188", token: "fakeToken-E-00000001", role: "canvas", project: "4336")
        try store.store(workflowId: "29768", token: "fakeToken-E-00000002", role: "deck", project: "4336")
        try store.storeSession("fakeSessionToBeCleared")
        store.removeAll()
        XCTAssertEqual(store.configuredRoles(project: "4336"), [])
        XCTAssertNil(store.session())
        XCTAssertNil(store.credential(role: "canvas", project: "4336"))
        XCTAssertNil(store.credential(role: "deck", project: "4336"))
        // 按 service 直接查 Security 框架，确认一条不剩
        let query = [kSecClass as String: kSecClassGenericPassword,
                     kSecAttrService as String: service,
                     kSecReturnAttributes as String: true,
                     kSecMatchLimit as String: kSecMatchLimitAll] as CFDictionary
        var result: AnyObject?
        XCTAssertEqual(SecItemCopyMatching(query, &result), errSecItemNotFound, "service 下仍有残留条目")
    }

    func testSessionRoundTrip() throws {
        XCTAssertNil(store.session())
        try store.storeSession("fakeSessionCookieValue.123")
        XCTAssertEqual(store.session(), "fakeSessionCookieValue.123")
        store.deleteSession()
        XCTAssertNil(store.session())
    }
}
