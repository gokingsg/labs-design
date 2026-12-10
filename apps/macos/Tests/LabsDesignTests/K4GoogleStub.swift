import Foundation
import LabsAlpha

/// K4 应用级回放：所有网络都由 URLProtocol 拦截，使用真实的账号路径与 SSE 解析器。
final class K4GoogleStub: URLProtocol, @unchecked Sendable {
    final class Server: @unchecked Sendable {
        enum Run { case consent, authInit, completed, autoConsented }
        enum Connection { case disconnected, partial, connected, expired }

        private let lock = NSLock()
        private var run: Run = .completed
        private var state: Connection = .connected
        private var runs = 0
        private var approvals: [Int] = []
        private var remembered: [Bool] = []
        private var inputs: [String] = []
        var nextRun: Run {
            get { lock.withLock { run } }
            set { lock.withLock { run = newValue } }
        }
        var connection: Connection {
            get { lock.withLock { state } }
            set { lock.withLock { state = newValue } }
        }
        var runCount: Int { lock.withLock { runs } }
        var postedConsents: [Int] { lock.withLock { approvals } }
        var postedAutoApprove: [Bool] { lock.withLock { remembered } }
        var calendarInputs: [String] { lock.withLock { inputs } }

        func respond(_ request: URLRequest) -> (status: Int, body: String, sse: Bool) {
            lock.withLock {
                guard request.value(forHTTPHeaderField: "Cookie") == "session=test-session" else { return (401, "{}", false) }
                switch request.url?.path {
                case "/webapi/auth/connection":
                    switch state {
                    case .disconnected: return (404, #"{"error":{"code":"NOT_FOUND"}}"#, false)
                    case .expired: return (401, "{}", false)
                    case .partial: return (200, #"{"userOAuth":{"isConnected":true,"scopes":[]}}"#, false)
                    case .connected:
                        let scopes = AlphaGoogleClient.requiredScopes.map { "\"\($0)\"" }.joined(separator: ",")
                        return (200, #"{"userOAuth":{"isConnected":true,"scopes":[\#(scopes)]}}"#, false)
                    }
                case "/webapi/event-trigger-provider/google/calendars":
                    return (200, #"{"calendars":[{"id":"owner@example.test","summary":"我的日历","primary":true,"accessRole":"owner"},{"id":"shared","summary":"团队共享日历","accessRole":"reader"},{"id":"busy","summary":"会议室","accessRole":"freeBusyReader"}]}"#, false)
                case "/webapi/auth/consent":
                    guard request.httpMethod == "POST", let data = Self.body(request),
                          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                          json["action"] as? String == "approve", let id = json["consentID"] as? Int, id == 42 else {
                        return (400, "{}", false)
                    }
                    approvals.append(id)
                    // 与生产一致：同意只放行正在等待的那次运行；只有 autoApprove 才让此后的运行不再询问。
                    let auto = json["autoApprove"] as? Bool ?? false
                    remembered.append(auto)
                    run = auto ? .autoConsented : .consent
                    return (200, "{}", false)
                case "/webapi/app/workflows/31291": return (200, #"{"versions":[{"id":1,"version":"1.0"}]}"#, false)
                case "/webapi/app/workflows/31291/run/1.0":
                    if let body = Self.body(request), let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: String],
                       let id = json["calendar_id"] { inputs.append(id) }
                    runs += 1
                    let stray = "event: node.completed\ndata: {\"outputs\":{\"access_token\":\"ya29.fake-k4-discard\"}}\n\n"
                    switch run {
                    case .consent:
                        return (200, stray + "event: auth.consent.required\ndata: {\"data\":{\"consent_id\":42}}\n\n"
                            + "event: workflow.progress\ndata: {}\n\n", true)
                    case .authInit: return (200, stray + "event: auth.init\ndata: {}\n\n", true)
                    case .completed, .autoConsented:
                        let notice = run == .autoConsented ? "event: auth.consent\ndata: {\"data\":{\"consent_id\":42}}\n\n" : ""
                        let event = Self.event(id: "review", summary: "品牌设计周会", response: "accepted")
                        let declined = Self.event(id: "declined", summary: "不展示的会议", response: "declined")
                        return (200, stray + notice + "event: workflow.completed\ndata: "
                            + #"{"data":{"outputs":{"events":[\#(event),\#(declined)],"error":"","count":2}}}"# + "\n\n", true)
                    }
                default: return (404, "{}", false)
                }
            }
        }

        private static func body(_ request: URLRequest) -> Data? {
            if let data = request.httpBody { return data }
            guard let stream = request.httpBodyStream else { return nil }
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 1024)
            let count = stream.read(&bytes, maxLength: bytes.count)
            return count > 0 ? Data(bytes.prefix(count)) : nil
        }

        private static func event(id: String, summary: String, response: String) -> String {
            #"{"eventId":"\#(id)","eventType":"default","summary":"\#(summary)","description":"示例日程","location":"线上","isAllDay":false,"startDate":"2026-12-10","endDate":"2026-12-10","fromTime":"14:00","toTime":"15:00","organizer":"","organizerName":"","attendees":["a@example.test","c_1885@resource.calendar.google.com"],"status":"confirmed","responseStatus":"\#(response)","htmlLink":"https://example.test/calendar","meetingLink":"","updatedAt":""}"#
        }
    }

    private static let lock = NSLock()
    private static var server: Server?
    static func install(_ server: Server) { lock.withLock { self.server = server } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let server = Self.lock.withLock({ Self.server }), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse)); return
        }
        let reply = server.respond(request)
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": reply.sse ? "text/event-stream" : "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
