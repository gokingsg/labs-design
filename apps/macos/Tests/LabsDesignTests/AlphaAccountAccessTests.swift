import XCTest
import LabsAlpha
@testable import LabsDesign

// AlphaAccessChecker：照搬 /api/alpha-access/status 的角色解析与去重。
final class AlphaAccountAccessTests: XCTestCase {
    private func checker(credentials: CredentialStore, transport: FakeAlphaTransport,
                         session: String? = nil) -> AlphaAccessChecker {
        AlphaAccessChecker(credentials: credentials, transport: transport, session: { session })
    }

    func testUnmappedRoleHasNoWorkflow() async throws {
        let transport = FakeAlphaTransport()
        let items = await checker(credentials: InMemoryCredentialStore(), transport: transport)
            .check(project: "4336")
        let vectorize = try XCTUnwrap(items.first { $0.role == "vectorize" })
        XCTAssertEqual(vectorize.availability, .unmapped)
        XCTAssertNil(vectorize.workflowId)
        XCTAssertEqual(vectorize.availability.message, "尚未接入工作流")
        XCTAssertEqual(items.count, 12, "ACCESS_ROLES 共 12 个角色")
    }

    func testMissingCredentialFallsBackToDefaultWorkflowIds() async {
        let transport = FakeAlphaTransport()
        let items = await checker(credentials: InMemoryCredentialStore(), transport: transport)
            .check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.workflowId, "27956", "统一工作流默认 id")
        XCTAssertEqual(items.first { $0.role == "refine" }?.workflowId, "27956")
        XCTAssertEqual(items.first { $0.role == "creative" }?.workflowId, "28174")
        for item in items {
            XCTAssertEqual(item.availability, .missing, "\(item.role) 无凭据应为 missing")
        }
        XCTAssertEqual(transport.accessCalls.count, 0, "没有凭证时不应发起检查")
    }

    func testAcceptedAndSameCredentialCheckedOnce() async {
        let credentials = InMemoryCredentialStore([
            "4076/canvas": ("27956", .token("fakeTokenCreds-0000000001")),
            "4076/creative": ("28174", .token("fakeTokenCreds-0000000002")),
        ])
        let transport = FakeAlphaTransport()
        let items = await checker(credentials: credentials, transport: transport).check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability, .status(.accepted))
        XCTAssertEqual(items.first { $0.role == "refine" }?.availability, .status(.accepted))
        XCTAssertEqual(items.first { $0.role == "creative" }?.availability, .status(.accepted))
        // generate/refine 共用 canvas 凭证（同一 workflowId + 凭证只查一次）+ creative 各一次
        XCTAssertEqual(transport.accessCalls.count, 2)
        XCTAssertEqual(transport.accessCalls.map(\.workflowId).sorted(), ["27956", "28174"])
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability.message, "API 凭据已通过验证")
    }

    func testDeniedToken() async {
        let credentials = InMemoryCredentialStore([
            "4076/canvas": ("27956", .token("fakeTokenDenied-0000000001")),
        ])
        let transport = FakeAlphaTransport()
        transport.accessResults["27956"] = .denied
        let items = await checker(credentials: credentials, transport: transport).check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability, .status(.denied))
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability.message, "凭据未通过验证")
    }

    func testAccountPathUsedWhenSignedInWithoutToken() async {
        let transport = FakeAlphaTransport()
        transport.accessResults["27956"] = .accountExpired
        let items = await checker(credentials: InMemoryCredentialStore(), transport: transport,
                                  session: "fakeCookie.account-1")
            .check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability, .status(.accountExpired))
        XCTAssertEqual(transport.accessCalls.first?.credential, .account(session: "fakeCookie.account-1"),
                       "令牌缺失且已登录时回退账号路径（源 token || userAccess.credential）")
    }

    func testUnreachable() async {
        let credentials = InMemoryCredentialStore([
            "4076/canvas": ("27956", .token("fakeTokenNet-00000000001")),
        ])
        let transport = FakeAlphaTransport()
        transport.defaultAccess = .unreachable
        let items = await checker(credentials: credentials, transport: transport).check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability, .status(.unreachable))
    }

    func testAccountPathDedupesPerWorkflowAcrossRoles() async {
        // 4336 全部角色无令牌、已登录：每个工作流 id 只查一次；generate/refine 共享 28188
        let transport = FakeAlphaTransport()
        let items = await checker(credentials: InMemoryCredentialStore(), transport: transport,
                                  session: "fakeCookie.account-2")
            .check(project: "4336")
        XCTAssertEqual(items.first { $0.role == "vectorize" }?.availability, .unmapped)
        XCTAssertEqual(transport.accessCalls.count, 10, "4336 有 10 个不同工作流 id")
        XCTAssertEqual(Set(transport.accessCalls.map(\.workflowId)).count, 10)
        XCTAssertEqual(items.first { $0.role == "generate" }?.workflowId, "28188")
        XCTAssertEqual(items.first { $0.role == "refine" }?.workflowId, "28188")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability,
                       items.first { $0.role == "refine" }?.availability)
    }

    func testImportedTokenTakesPrecedenceOverAccount() async {
        // 既有令牌又已登录：用令牌（源 `token || userAccess.credential`，令牌优先）
        let credentials = InMemoryCredentialStore([
            "4076/canvas": ("27956", .token("fakeTokenWins-00000000001")),
        ])
        let transport = FakeAlphaTransport()
        let items = await checker(credentials: credentials, transport: transport,
                                  session: "fakeCookie.account-3")
            .check(project: "4076")
        XCTAssertEqual(items.first { $0.role == "generate" }?.availability, .status(.accepted))
        XCTAssertEqual(transport.accessCalls.first?.credential, .token("fakeTokenWins-00000000001"))
    }
}
