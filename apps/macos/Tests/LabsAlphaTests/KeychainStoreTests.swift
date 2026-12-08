import XCTest
import LabsAlpha

// KeychainCredentialStore：测试用独立 service 名，每个用例前后清空自己创建的条目。
final class KeychainStoreTests: XCTestCase {
    // 每个测试类用独立 service 名，避免并行执行时互相污染
    private let service = "io.insea.labs-design.alpha.tests.keychain"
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

    func testSessionRoundTrip() throws {
        XCTAssertNil(store.session())
        try store.storeSession("fakeSessionCookieValue.123")
        XCTAssertEqual(store.session(), "fakeSessionCookieValue.123")
        store.deleteSession()
        XCTAssertNil(store.session())
    }
}
