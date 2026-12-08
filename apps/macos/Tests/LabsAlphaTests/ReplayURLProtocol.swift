import Foundation

/// 测试用网络拦截：所有请求都在本类内回放，绝不访问真实网络。
/// 用 `enqueue` 按顺序预备响应；`requests` 记录已发生的请求（含方法与请求头，供断言）。
final class ReplayURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub {
        var status: Int = 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        var body: Data = Data()
        /// 非空时逐块发送（SSE）；发完即结束连接。
        var chunks: [Data]?
        /// true 时永不响应（测超时）。
        var hang = false
    }

    struct Recorded {
        var url: String
        var method: String
        var headers: [String: String]
        var body: Data?
    }

    private static let lock = NSLock()
    private static var stubs: [Stub] = []
    private static var recorded: [Recorded] = []

    static func reset() {
        lock.lock(); stubs = []; recorded = []; lock.unlock()
    }

    static func enqueue(_ stub: Stub) {
        lock.lock(); stubs.append(stub); lock.unlock()
    }

    static var requests: [Recorded] { lock.lock(); defer { lock.unlock() }; return recorded }

    static func makeSession(requestTimeout: TimeInterval = 30, resourceTimeout: TimeInterval = 60) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReplayURLProtocol.self]
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let stub = Self.stubs.isEmpty ? nil : Self.stubs.removeFirst()
        Self.recorded.append(Recorded(
            url: request.url?.absoluteString ?? "",
            method: request.httpMethod ?? "GET",
            headers: request.allHTTPHeaderFields ?? [:],
            body: request.httpBody ?? Self.readBody(from: request.httpBodyStream)))
        Self.lock.unlock()

        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        if stub.hang { return }   // 永不响应，等客户端超时

        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status,
                                       httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let chunks = stub.chunks {
            for chunk in chunks { client?.urlProtocol(self, didLoad: chunk) }
        } else if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// URLSession 常把请求体放进 httpBodyStream 而不是 httpBody；录下来供断言。
    private static func readBody(from stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data.isEmpty ? nil : data
    }
}
