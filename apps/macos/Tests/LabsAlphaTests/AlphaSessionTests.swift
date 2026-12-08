import XCTest
import LabsAlpha

// AlphaSession：照搬 alpha-session.js 的 update/active/expire 与 cookie、工作流 id 校验。
final class AlphaSessionTests: XCTestCase {
    func testUpdateValidatesCookieAndRevision() {
        let session = AlphaSession()
        session.update(session: "带空格非法 cookie", revision: 1)
        XCTAssertFalse(session.signedIn, "非法 cookie 字符视为未登录（validCookie）")
        session.update(session: "valid-session.abc", revision: 2)
        XCTAssertTrue(session.signedIn)
        session.update(session: "other", revision: 1)
        XCTAssertEqual(session.current.session, "valid-session.abc", "revision 回退的更新被忽略")
    }

    func testExpireOnlyWhenSnapshotIsCurrent() {
        var expiredRevision: Int?
        let session = AlphaSession(session: "s1", revision: 3, onExpired: { expiredRevision = $0 })
        let current = session.current
        session.update(session: "s2", revision: 4)   // 新登录
        session.expire(current)                       // 旧快照的 401 不得误杀新登录
        XCTAssertTrue(session.signedIn)
        XCTAssertNil(expiredRevision)
        session.expire(session.current)
        XCTAssertFalse(session.signedIn)
        XCTAssertEqual(expiredRevision, 4)
    }

    func testWorkflowIdValidationAndAccessCache() {
        XCTAssertTrue(AlphaSession.validWorkflow("27956"))
        XCTAssertFalse(AlphaSession.validWorkflow("27956a"))
        XCTAssertFalse(AlphaSession.validWorkflow("1234567890123"))

        let session = AlphaSession(session: "s", revision: 0)
        let value = AlphaSession.ResolvedAccess(status: .accepted, version: "1.0")
        session.cacheAccess(workflowId: "27956", value: value)
        XCTAssertEqual(session.cachedAccess(workflowId: "27956"), value)
        session.update(session: "s2", revision: 1)   // 会话更新清空缓存
        XCTAssertNil(session.cachedAccess(workflowId: "27956"))
    }
}
