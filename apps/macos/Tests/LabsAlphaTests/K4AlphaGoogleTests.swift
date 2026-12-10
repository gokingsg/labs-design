import Foundation
import LabsAlpha
import XCTest

final class K4AlphaGoogleTests: XCTestCase {
    override func setUp() { ReplayURLProtocol.reset() }

    private let base = URL(string: "https://k4.invalid")!
    private let account = AlphaSession(session: "k4-test-session", revision: 5)
    private func client() -> AlphaGoogleClient {
        AlphaGoogleClient(accountSession: account, base: base, session: ReplayURLProtocol.makeSession())
    }

    func testConnectionAndCalendarList() async throws {
        let client = client()
        let snapshot = account.current
        stub(404, #"{"error":{"code":"NOT_FOUND"}}"#)
        stub(200, #"{"userOAuth":{"isConnected":false,"scopes":[]}}"#)
        stub(200, connection(Array(AlphaGoogleClient.requiredScopes.prefix(1))))
        stub(200, connection(AlphaGoogleClient.requiredScopes))
        stub(400, #"{"error":{"message":"Google account not connected"}}"#)
        stub(400, #"{"error":{"message":"别的错误"}}"#)
        stub(200, #"{"calendars":[{"id":"a@b.test","summary":"主日历","primary":true,"accessRole":"owner"},{"id":"shared","summary":"共享日历","accessRole":"reader","description":"示例"},{"id":"busy","summary":"同事","accessRole":"freeBusyReader"}]}"#)
        let states = try await [client.connection(account: snapshot), client.connection(account: snapshot),
                                client.connection(account: snapshot), client.connection(account: snapshot)]
        XCTAssertEqual(states.map(\.isConnected), [false, false, true, true])
        XCTAssertEqual(states.map(\.hasCalendarScopes), [false, false, false, true])
        await expect(.notConnected) { _ = try await client.calendars(account: snapshot) }
        await expect(.requestFailed(400)) { _ = try await client.calendars(account: snapshot) }
        let calendars = try await client.calendars(account: snapshot)
        XCTAssertEqual(calendars.map(\.canReadEvents), [true, true, false])
        XCTAssertEqual(calendars[1].description, "示例")
        XCTAssertTrue(ReplayURLProtocol.requests.allSatisfy { $0.headers["Cookie"] == "session=k4-test-session" })
        XCTAssertEqual(ReplayURLProtocol.requests.first?.url, "https://k4.invalid/webapi/auth/connection?provider=google")
    }

    func testAuthorizationURLAndPolling() async throws {
        let client = client()
        let components = try XCTUnwrap(URLComponents(url: client.authorizationURL, resolvingAgainstBaseURL: true))
        XCTAssertEqual(components.path, "/userauth/launch")
        XCTAssertEqual(components.queryItems, [.init(name: "provider", value: "google"), .init(name: "grant_type", value: "2"),
                    .init(name: "scopes", value: AlphaGoogleClient.requiredScopes.joined(separator: " ")), .init(name: "show_close", value: "true")])
        XCTAssertTrue(components.percentEncodedQuery?.contains("%20") == true)
        XCTAssertFalse(client.authorizationURL.absoluteString.contains("k4-test-session"))
        stub(404, "{}")
        stub(200, connection(Array(AlphaGoogleClient.requiredScopes.prefix(1))))
        stub(200, connection(AlphaGoogleClient.requiredScopes))
        let authorized = try await client.waitForAuthorization(account: account.current, interval: .milliseconds(1), timeout: .seconds(2))
        XCTAssertTrue(authorized.hasCalendarScopes)
        XCTAssertEqual(ReplayURLProtocol.requests.count, 3)
    }

    func testPollTimeoutCancelsInFlightRequestAndCancellationStopsWaiting() async {
        let client = client()
        let snapshot = account.current
        ReplayURLProtocol.enqueue(.init(hang: true))
        await expect(.authorizationTimedOut) {
            _ = try await client.waitForAuthorization(account: snapshot, interval: .milliseconds(1), timeout: .milliseconds(90))
        }
        XCTAssertEqual(ReplayURLProtocol.requests.count, 1)
        let task = Task { try await client.waitForAuthorization(account: snapshot, interval: .seconds(30)) }
        task.cancel()
        do { _ = try await task.value; XCTFail("取消后不应返回授权成功") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(ReplayURLProtocol.requests.count, 1)
    }

    func test401ExpiresOnlyCurrentAccountAndNetworkErrorIsMapped() async {
        let client = client()
        let snapshot = account.current
        stub(401, "{}")
        await expect(.accountExpired) { _ = try await client.connection(account: snapshot) }
        XCTAssertFalse(account.signedIn)
        account.update(session: "new-test-session", revision: 6)
        await expect(.accountExpired) { _ = try await client.connection(account: snapshot) }
        XCTAssertTrue(account.signedIn)
        await expect(.network) { _ = try await client.connection(account: self.account.current) }
    }

    func testEventDecodingAndDiscardedFrames() async throws {
        let client = client()
        let result = try await work(client: client, completion: #"{"outputs":{"error":"","count":3,"events":["# + [
            event("all-day", allDay: true, end: "2026-12-10"),
            event("timed", allDay: false, end: "2026-12-10"),
            event("multi-day", allDay: false, end: "2026-12-11")
        ].joined(separator: ",") + "]}}")
        XCTAssertEqual(result.events.map(\.id), ["team/+ 日历/all-day", "team/+ 日历/timed", "team/+ 日历/multi-day"])
        XCTAssertEqual(result.events.map(\.fromTime), ["", "09:00", "09:00"])
        XCTAssertEqual(result.events.last?.endDate, "2026-12-11")
        XCTAssertEqual(result.events.last?.eventType, "default")
        XCTAssertFalse(result.mock)
        XCTAssertFalse(String(reflecting: result).contains("ya29."))
        let run = try XCTUnwrap(ReplayURLProtocol.requests.last)
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(run.body)) as? [String: String]
        XCTAssertEqual(body, ["time_min":"2026-12-10T08:00:00+08:00", "time_max":"2026-12-11T08:00:00+08:00",
                              "calendar_id":"team%2F%2B%20%E6%97%A5%E5%8E%86", "time_zone":"Asia/Singapore"])
        XCTAssertTrue(run.url.hasSuffix("/run/1.0?webapp=true&sse=true"))
        XCTAssertEqual(run.headers["Cookie"], "session=k4-test-session")
    }

    func testWorkflowErrorAndAbortedFrameDoNotRelayServerText() async {
        let client = client()
        await expect(.workflowFailed) {
            _ = try await self.work(client: client, completion: #"{"outputs":{"error":"ya29.mock-workflow-body","events":[]}}"#)
        }
        await expect(.workflowFailed) {
            _ = try await self.work(client: client, completion: #"{"message":"ya29.mock-aborted"}"#, name: "node.aborted")
        }
    }

    private func expect(_ expected: AlphaGoogleError, _ work: () async throws -> Void,
                        file: StaticString = #filePath, line: UInt = #line) async {
        do { try await work(); XCTFail("应返回 Google 请求错误", file: file, line: line) }
        catch {
            XCTAssertEqual(error as? AlphaGoogleError, expected, file: file, line: line)
            XCTAssertFalse(error.localizedDescription.contains("ya29."), file: file, line: line)
        }
    }

    private func work(client: AlphaGoogleClient, completion: String, name: String = "workflow.completed") async throws -> AlphaGoogleEvents {
        stub(200, #"{"versions":[{"id":1,"version":"1.0"}]}"#)
        let stream = "event: node.completed\ndata: {\"access_token\":\"ya29.mock-ignored\"}\n\nevent: \(name)\ndata: \(completion)\n\n"
        ReplayURLProtocol.enqueue(.init(headers: ["Content-Type": "text/event-stream"], body: Data(stream.utf8)))
        let calendar = try JSONDecoder().decode(AlphaGoogleCalendar.self, from: Data(#"{"id":"team/+ 日历","summary":"示例","accessRole":"reader"}"#.utf8))
        let date = ISO8601DateFormatter().date(from: "2026-12-10T00:00:00Z")!
        return try await client.events(workflowId: "31291", calendar: calendar, from: date, until: date.addingTimeInterval(86400),
                                       timeZone: TimeZone(identifier: "Asia/Singapore")!, account: account.current)
    }

    private func event(_ id: String, allDay: Bool, end: String) -> String {
        #"{"eventId":"\#(id)","eventType":"default","summary":"示例日程","description":"","location":"","isAllDay":\#(allDay),"startDate":"2026-12-10","endDate":"\#(end)","fromTime":"\#(allDay ? "" : "09:00")","toTime":"\#(allDay ? "" : "10:00")","organizer":"","organizerName":"","attendees":[],"status":"confirmed","responseStatus":"accepted","htmlLink":"","meetingLink":"","updatedAt":""}"#
    }

    private func connection(_ scopes: [String]) -> String {
        #"{"userOAuth":{"isConnected":true,"scopes":[\#(scopes.map { "\"\($0)\"" }.joined(separator: ","))]}}"#
    }

    private func stub(_ status: Int, _ body: String) {
        ReplayURLProtocol.enqueue(.init(status: status, body: Data(body.utf8)))
    }
}
