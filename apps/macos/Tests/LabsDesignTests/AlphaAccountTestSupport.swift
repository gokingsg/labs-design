import Foundation
import LabsAlpha
import LabsGraphCore

/// 记录调用的假传输层（可用性检查测试用；run/upload/download 不会被调到，仅占位）。
final class FakeAlphaTransport: AlphaTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(workflowId: String, credential: AlphaCredential)] = []
    var accessCalls: [(workflowId: String, credential: AlphaCredential)] { lock.withLock { calls } }
    /// key 为 workflowId；缺省用 defaultAccess。
    var accessResults: [String: AlphaAccessStatus] = [:]
    var defaultAccess: AlphaAccessStatus = .accepted

    func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus {
        lock.withLock { calls.append((workflowId, credential)) }
        return lock.withLock { accessResults[workflowId] ?? defaultAccess }
    }

    func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult {
        AlphaRunResult(status: .aborted, errorMessage: "占位传输层，未实现", mock: true)
    }
    func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String { "unused" }
    func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
        (Data(), "application/octet-stream")
    }
}

/// LabsDesignTests 自己的回放协议（与 LabsAlphaTests 的 ReplayURLProtocol 同款，目标内自包含）。
/// 所有请求都在本类内回放，绝不访问真实网络。
final class AlphaAccountReplayProtocol: URLProtocol, @unchecked Sendable {
    struct Stub {
        var status: Int = 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        var body: Data = Data()
    }

    struct Recorded {
        var method: String
        var url: String
    }

    private static let lock = NSLock()
    private static var stubs: [Stub] = []
    private static var recorded: [Recorded] = []

    static func reset() { lock.withLock { stubs = []; recorded = [] } }
    static func enqueue(_ stub: Stub) { lock.withLock { stubs.append(stub) } }
    static var requests: [Recorded] { lock.withLock { recorded } }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AlphaAccountReplayProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let stub: Stub? = Self.lock.withLock {
            Self.recorded.append(Recorded(method: request.httpMethod ?? "GET",
                                          url: request.url?.absoluteString ?? ""))
            return Self.stubs.isEmpty ? nil : Self.stubs.removeFirst()
        }
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status,
                                       httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty { client?.urlProtocol(self, didLoad: stub.body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// 记录浏览器打开的 URL（打开浏览器是注入闭包，测试只记录）。
final class AlphaAccountBrowserRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URL] = []
    var urls: [URL] { lock.withLock { recorded } }
    func record(_ url: URL) { lock.withLock { recorded.append(url) } }
}

/// 测试临时目录：一律放在仓库内 `apps/macos/.build/pc11-tmp/`（卫生要求，不写 /tmp）。
enum Pc11DesignTemp {
    static let root: URL = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/pc11-tmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func subdirectory(_ name: String = UUID().uuidString) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// 轮询等待异步状态到位。
func waitForCondition(timeout: TimeInterval = 3, _ condition: @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return condition()
}
