import Darwin
import Foundation
import XCTest
@testable import LabsWebCapture

final class CP5FigmaBridgeTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let fixture = Data("""
    { "format": "labs-figma-capture/1", "mock": true, "title": "测试抓取", "views": {"pc":{}, "mobile":{}} }

    """.utf8)

    private struct Reply {
        let data: Data
        let response: HTTPURLResponse
        var status: Int { response.statusCode }
        func json() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        func expectError(_ code: Int, _ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
            XCTAssertEqual(status, code, file: file, line: line)
            XCTAssertEqual(try json()["error"] as? String, message, file: file, line: line)
        }
    }

    private func request(_ port: UInt16, _ path: String, method: String = "GET", body: Data? = nil) async throws -> Reply {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 5
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if method == "OPTIONS" {
            request.setValue("null", forHTTPHeaderField: "Origin")
            request.setValue("POST", forHTTPHeaderField: "Access-Control-Request-Method")
            request.setValue("true", forHTTPHeaderField: "Access-Control-Request-Private-Network")
        }
        let (data, response) = try await session.data(for: request)
        return Reply(data: data, response: try XCTUnwrap(response as? HTTPURLResponse))
    }

    private func post(_ port: UInt16, _ path: String, _ json: [String: Any]) async throws -> Bool? {
        let reply = try await request(port, path, method: "POST", body: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(reply.status, 200)
        return try reply.json()["ok"] as? Bool
    }

    private func pending(_ port: UInt16) async throws -> [String: Any] {
        try await request(port, "/api/pending").json()
    }

    private func identity(_ port: UInt16, id: String) async throws -> [String: String] {
        let payload = try await pending(port)
        var value = try XCTUnwrap(payload["pending"] as? [String: String])
        XCTAssertEqual(value.removeValue(forKey: "title"), "测试抓取")
        XCTAssertEqual(value["id"], id)
        XCTAssertFalse(value["requestId", default: ""].isEmpty)
        XCTAssertFalse(value["serverId", default: ""].isEmpty)
        return value
    }

    private func folder() throws -> URL {
        let url = Self.root.appendingPathComponent("apps/macos/.build/cp7-tmp/cp5-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor private func start(_ bridge: LocalFigmaBridge) async throws -> UInt16 {
        try bridge.start()
        let deadline = ContinuousClock.now + .seconds(6)
        while ContinuousClock.now < deadline {
            if case .listening(let port) = bridge.state { return port }
            if case .failed(let reason) = bridge.state { throw CaptureError.io(reason) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CaptureError.io("等待测试桥接启动超时。")
    }

    @MainActor func testDiscoveryPreflightAndPollingTimeout() async throws {
        let bridge = LocalFigmaBridge(ports: 9537...9546, pollTimeout: .milliseconds(400))
        defer { bridge.stop() }
        XCTAssertEqual(bridge.state, .stopped)
        let port = try await start(bridge)
        let info = try await request(port, "/api/server-info")
        let details = try info.json()
        XCTAssertEqual(info.status, 200)
        XCTAssertEqual(details["name"] as? String, "Labs Design")
        XCTAssertEqual(details["appId"] as? String, "labs-design")
        XCTAssertEqual(details["protocol"] as? String, "labs-figma-bridge/1")
        let serverId = try XCTUnwrap(details["serverId"] as? String)
        XCTAssertFalse(serverId.isEmpty)
        try bridge.start()
        let unchanged = try await request(port, "/api/server-info").json()
        XCTAssertEqual(unchanged["serverId"] as? String, serverId)
        XCTAssertEqual(bridge.state, .listening(port: port))

        let options = try await request(port, "/api/sync-done", method: "OPTIONS")
        XCTAssertEqual(options.status, 204)
        XCTAssertTrue(options.data.isEmpty)
        XCTAssertEqual(options.response.value(forHTTPHeaderField: "Access-Control-Allow-Private-Network"), "true")
        let missing = try await request(port, "/api/server-info", method: "POST", body: Data("{}".utf8))
        try missing.expectError(404, "没有此功能")
        for reply in [info, options, missing] {
            for (header, value) in ["Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
                                    "Access-Control-Allow-Headers": "Content-Type", "Cache-Control": "no-store", "Connection": "close"] {
                XCTAssertEqual(reply.response.value(forHTTPHeaderField: header), value)
            }
        }

        let expired = expectation(description: "轮询超时后退回监听")
        var changes: [FigmaBridgeState] = []
        bridge.onStateChange = { state in
            changes.append(state)
            if state == .listening(port: port) { expired.fulfill() }
        }
        let poll = try await request(port, "/api/pending?plugin=1.0.0")
        XCTAssertEqual(poll.status, 200)
        XCTAssertTrue(try poll.json()["pending"] is NSNull)
        await fulfillment(of: [expired], timeout: 6)
        XCTAssertEqual(changes, [.connected(port: port, pluginVersion: "1.0.0"), .listening(port: port)])
        bridge.onStateChange = nil
        bridge.stop()
        XCTAssertEqual(bridge.state, .stopped)
        let next = try await start(bridge)
        let changed = try await request(next, "/api/server-info").json()
        XCTAssertNotEqual(changed["serverId"] as? String, serverId)
    }

    @MainActor func testCaptureValidationRawBytesAndDeletion() async throws {
        let bridge = LocalFigmaBridge()
        defer { bridge.stop() }
        let port = try await start(bridge)
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent(CaptureLayout.figmaImportFile)
        func expectInvalid() {
            XCTAssertThrowsError(try bridge.enqueue(captureFolder: folder, title: "测试抓取")) {
                XCTAssertEqual($0 as? CaptureError, .io("抓取记录缺少可导入的图层文件，请重新抓取。"))
            }
        }
        expectInvalid()
        try Data("不是 JSON".utf8).write(to: file)
        expectInvalid()
        try Data(#"{"format":"labs-figma-capture/2"}"#.utf8).write(to: file)
        expectInvalid()
        try Self.fixture.write(to: file)
        let id = try bridge.enqueue(captureFolder: folder, title: "测试抓取")
        let task = try await identity(port, id: id)
        let url = "/api/captures/\(id)?requestId=\(try XCTUnwrap(task["requestId"]))"
        try await request(port, "/api/captures/\(id)?requestId=旧任务").expectError(409, "该导入任务已失效")
        try await request(port, url.replacingOccurrences(of: id, with: "旧编号")).expectError(409, "该导入任务已失效")
        let updated = Self.fixture + Data("\r\n  ".utf8)
        try updated.write(to: file)
        let result = try await request(port, url)
        XCTAssertEqual(result.status, 200)
        XCTAssertEqual(result.data, updated)
        XCTAssertEqual(result.response.value(forHTTPHeaderField: "Content-Type"), "application/json")
        try FileManager.default.removeItem(at: file)
        try await request(port, url).expectError(410, "抓取记录已被删除")
    }

    @MainActor func testReplacementAndCompletionRules() async throws {
        let bridge = LocalFigmaBridge()
        defer { bridge.stop() }
        let port = try await start(bridge)
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Self.fixture.write(to: folder.appendingPathComponent(CaptureLayout.figmaImportFile))
        var events: [LocalFigmaBridge.Event] = []
        bridge.onEvent = { events.append($0) }
        func queue() async throws -> (String, [String: String]) {
            let id = try bridge.enqueue(captureFolder: folder, title: "测试抓取")
            return (id, try await identity(port, id: id))
        }
        func complete(_ task: [String: String], success: Bool = true, mobile: Int? = 5, error: String? = nil) async throws -> Bool? {
            var result: [String: Any] = task
            result["success"] = success
            var imports: [[String: Any]] = [["size": "pc", "frameId": "测试:1", "nodeCount": 12]]
            if let mobile { imports.append(["size": "mobile", "frameId": "测试:2", "nodeCount": mobile]) }
            result["imports"] = imports
            result["error"] = error
            return try await post(port, "/api/sync-done", result)
        }
        let (_, waiting) = try await queue()
        let (startedID, running) = try await queue()
        var accepted = try await post(port, "/api/sync-start", waiting)
        XCTAssertEqual(accepted, false)
        accepted = try await complete(running)
        XCTAssertEqual(accepted, false)
        accepted = try await post(port, "/api/sync-start", running.merging(["serverId": "旧实例"]) { _, newer in newer })
        XCTAssertEqual(accepted, false)
        accepted = try await post(port, "/api/sync-start", running)
        XCTAssertEqual(accepted, true)
        accepted = try await post(port, "/api/sync-start", running)
        XCTAssertEqual(accepted, false)
        let (newID, current) = try await queue()
        accepted = try await complete(running)
        XCTAssertEqual(accepted, false)
        accepted = try await post(port, "/api/sync-start", current)
        XCTAssertEqual(accepted, true)
        try await request(port, "/api/sync-done", method: "POST", body: Data("不合法".utf8))
            .expectError(400, "请求 JSON 无效")
        accepted = try await complete(current)
        XCTAssertEqual(accepted, true)
        accepted = try await complete(current)
        XCTAssertEqual(accepted, true)
        XCTAssertEqual(events, [.taken(id: startedID), .taken(id: newID), .succeeded(id: newID, nodeCounts: [.pc: 12, .mobile: 5])])
        let cleared = try await pending(port)
        XCTAssertTrue(cleared["pending"] is NSNull)

        for (success, count, detail) in [(true, nil, nil), (true, 0, nil), (false, 5, "测试导入失败")] as [(Bool, Int?, String?)] {
            let (id, identity) = try await queue()
            _ = try await post(port, "/api/sync-start", identity)
            accepted = try await complete(identity, success: success, mobile: count, error: detail)
            XCTAssertEqual(accepted, true)
            XCTAssertEqual(events.last, .failed(id: id, reason: detail ?? "插件没有返回完整画板，请重试。"))
        }
        // 部分抓取只要求产物中实际存在的宽度。
        try Data(#"{"format":"labs-figma-capture/1","mock":true,"views":{"pc":{}}}"#.utf8)
            .write(to: folder.appendingPathComponent(CaptureLayout.figmaImportFile))
        let (partialID, partial) = try await queue()
        _ = try await post(port, "/api/sync-start", partial)
        accepted = try await complete(partial, mobile: nil)
        XCTAssertEqual(accepted, true)
        XCTAssertEqual(events.last, .succeeded(id: partialID, nodeCounts: [.pc: 12]))
    }

    @MainActor func testHTTPFramingHostLimitsAndIdleTimeout() async throws {
        let bridge = LocalFigmaBridge(ports: 9537...9546, idleTimeout: .seconds(2))
        defer { bridge.stop() }
        let port = try await start(bridge)
        let bodyLimit = 1024 * 1024
        let exact = try await request(port, "/api/sync-start", method: "POST",
                                      body: Data("{}".utf8) + Data(repeating: 32, count: bodyLimit - 2))
        XCTAssertEqual(exact.status, 200)
        XCTAssertEqual(try exact.json()["ok"] as? Bool, false)
        let host = "Host: 127.0.0.1:\(port)\r\n"
        // 超量在收到头时即拒绝。不要边读响应边持续写超限请求体，否则提前关闭会和客户端写入竞争，
        // CFNetwork 可能先报断链而不返回已发出的 413。
        let tooLarge = try await raw(port, "POST /api/sync-start HTTP/1.1\r\n\(host)Content-Length: \(bodyLimit + 1)\r\n\r\n")
        XCTAssertTrue(tooLarge.hasPrefix("HTTP/1.1 413 "), tooLarge)
        XCTAssertTrue(tooLarge.contains("请求头或请求体超出大小限制"), tooLarge)
        let headerPrefix = "GET /api/server-info HTTP/1.1\r\n\(host)X-Test: "
        let exactHeader = headerPrefix + String(repeating: "x", count: 16 * 1024 - headerPrefix.utf8.count - 4) + "\r\n\r\n"
        let exactResponse = try await raw(port, exactHeader)
        XCTAssertTrue(exactResponse.hasPrefix("HTTP/1.1 200 "))
        for (request, status) in [
            ("GET /api/server-info HTTP/1.1\r\nHost: localhost:\(port)\r\n\r\n", 200),
            ("GET /api/server-info HTTP/1.1\r\nHost: 非法.test:\(port)\r\n\r\n", 403),
            ("OPTIONS /api/pending HTTP/1.1\r\nHost: 127.0.0.1:1\r\n\r\n", 403),
            ("GET /api/pending HTTP/1.1\r\n\r\n", 403),
            ("GET /api/pending HTTP/1.1\r\n\(host)\(host)\r\n", 403),
            ("POST /api/sync-start HTTP/1.1\r\n\(host)Transfer-Encoding: chunked\r\n\r\n", 400),
            ("POST /api/sync-start HTTP/1.1\r\n\(host)Content-Length: 0\r\nContent-Length: 0\r\n\r\n", 400),
            ("POST /api/sync-start HTTP/1.1\r\n\(host)\r\n", 411),
            ("POST /api/sync-start HTTP/1.1\r\n\(host)Content-Length: 999999999999999999999\r\n\r\n", 413),
            (headerPrefix + String(repeating: "x", count: 16 * 1024 - headerPrefix.utf8.count), 413)
        ] {
            let text = try await raw(port, request)
            XCTAssertTrue(text.hasPrefix("HTTP/1.1 \(status) "), "实际响应：\(text)")
            XCTAssertTrue(text.contains("Access-Control-Allow-Origin: *"))
        }
        let idle = try await raw(port, "GET /api/pending HTTP/1.1\r\n\(host)")
        XCTAssertEqual(idle, "")
    }

    @MainActor func testPortFallbackExhaustionLoopbackAndStop() async throws {
        let blocker = try boundSocket(9537, listening: true)
        defer { close(blocker) }
        let failed = LocalFigmaBridge(ports: 9537...9537)
        let message = "本机端口 9537–9537 均被占用，无法连接 Figma 插件。"
        do {
            _ = try await start(failed)
            XCTFail("端口已被占用，不应完成绑定。")
        } catch { XCTAssertEqual(error as? CaptureError, .io(message)) }
        XCTAssertEqual(failed.state, .failed(message))

        let bridge = LocalFigmaBridge()
        defer { bridge.stop() }
        let port = try await start(bridge)
        XCTAssertEqual(port, 9538)
        let (status, output) = try await runProcess(URL(fileURLWithPath: "/usr/sbin/lsof"),
                                             ["-nP", "-a", "-p", "\(getpid())", "-iTCP:\(port)", "-sTCP:LISTEN"])
        XCTAssertEqual(status, 0, output)
        let listeners = output.split(separator: "\n").filter { $0.hasSuffix("(LISTEN)") }
        XCTAssertEqual(listeners.count, 1, output)
        XCTAssertTrue(listeners.allSatisfy { $0.contains("IPv4") && $0.contains("TCP 127.0.0.1:\(port) (LISTEN)") }, output)
        print("CP5 监听检查：127.0.0.1:\(port)（IPv4）")

        let client = try boundSocket(port, listening: false)
        defer { close(client) }
        try writeSocket(client, "GET /api/pending HTTP/1.1\r\n")
        let (established, sockets) = try await runProcess(URL(fileURLWithPath: "/usr/sbin/lsof"),
            ["-nP", "-a", "-p", "\(getpid())", "-iTCP:\(port)", "-sTCP:ESTABLISHED"])
        XCTAssertEqual(established, 0, sockets)
        XCTAssertTrue(sockets.contains("TCP 127.0.0.1:\(port)->"), sockets)
        bridge.stop()
        XCTAssertEqual(bridge.state, .stopped)
        let closed = try await Task.detached { try readSocket(client, allowReset: true) }.value
        XCTAssertTrue(closed.isEmpty)
        let reuse = LocalFigmaBridge(ports: port...port)
        defer { reuse.stop() }
        for attempt in 0..<20 {
            do {
                let rebound = try await start(reuse)
                XCTAssertEqual(rebound, port)
                return
            } catch where attempt < 19 { try await Task.sleep(for: .milliseconds(100)) }
        }
    }

    @MainActor func testPluginEndToEnd() async throws {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let node = path.split(separator: ":").map { URL(fileURLWithPath: String($0)).appendingPathComponent("node") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        guard let node else { throw XCTSkip("找不到 node，跳过真实 HTTP 插件端到端用例。") }
        let bridge = LocalFigmaBridge()
        defer { bridge.stop() }
        let port = try await start(bridge)
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Self.fixture.write(to: folder.appendingPathComponent(CaptureLayout.figmaImportFile))
        let id = try bridge.enqueue(captureFolder: folder, title: "测试抓取")
        var events: [LocalFigmaBridge.Event] = []
        bridge.onEvent = { events.append($0) }
        let script = Self.root.appendingPathComponent("figma-plugin/tests/cp5-e2e.mjs")
        let (status, output) = try await runProcess(node, [script.path, String(port)])
        print(output)
        XCTAssertEqual(status, 0, output)
        XCTAssertEqual(events, [.taken(id: id), .succeeded(id: id, nodeCounts: [.pc: 12, .mobile: 5])])
    }
}

private func runProcess(_ executable: URL, _ arguments: [String]) async throws -> (Int32, String) {
    try await withCheckedThrowingContinuation { continuation in
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { child in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            continuation.resume(returning: (child.terminationStatus, String(decoding: data, as: UTF8.self)))
        }
        do { try process.run() } catch { continuation.resume(throwing: error) }
    }
}

private func raw(_ port: UInt16, _ text: String) async throws -> String {
    try await Task.detached {
        let socket = try boundSocket(port, listening: false)
        defer { close(socket) }
        try writeSocket(socket, text)
        return try readSocket(socket)
    }.value
}

private func boundSocket(_ port: UInt16, listening: Bool) throws -> Int32 {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { throw socketError() }
    do {
        var option: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &option, socklen_t(MemoryLayout.size(ofValue: option)))
        if listening {
            // 允许前一个用例留下的 TIME_WAIT，不与仍在监听的套接字共享端口。
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &option, socklen_t(MemoryLayout.size(ofValue: option)))
        }
        var time = timeval(tv_sec: 7, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout.size(ofValue: time)))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout.size(ofValue: time)))
        var address = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET),
                                  sin_port: port.bigEndian, sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")),
                                  sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                let length = socklen_t(MemoryLayout<sockaddr_in>.size)
                return listening ? bind(fd, $0, length) : connect(fd, $0, length)
            }
        }
        guard result == 0, !listening || listen(fd, 8) == 0 else { throw socketError() }
        return fd
    } catch { close(fd); throw error }
}

private func writeSocket(_ fd: Int32, _ text: String) throws {
    try Data(text.utf8).withUnsafeBytes { bytes in
        var offset = 0
        while offset < bytes.count {
            let count = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            guard count > 0 else { throw socketError() }
            offset += count
        }
    }
}

private func readSocket(_ fd: Int32, allowReset: Bool = false) throws -> String {
    var result = Data(), buffer = [UInt8](repeating: 0, count: 4096)
    while true {
        let size = recv(fd, &buffer, buffer.count, 0)
        if size == 0 || (size < 0 && allowReset && errno == ECONNRESET) { break }
        guard size > 0 else { throw socketError() }
        result.append(contentsOf: buffer.prefix(size))
    }
    return String(decoding: result, as: UTF8.self)
}

private func socketError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
