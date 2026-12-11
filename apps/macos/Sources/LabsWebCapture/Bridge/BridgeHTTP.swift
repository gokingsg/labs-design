import Foundation
import Network

struct BridgeHTTPRequest {
    let method: String
    let target: String
    let body: Data
}

struct BridgeHTTPResponse: Error {
    let status: Int
    let body: Data

    static func json(_ value: [String: Any], status: Int = 200) -> Self {
        Self(status: status, body: try! JSONSerialization.data(withJSONObject: value))
    }

    static func error(_ status: Int, _ message: String) -> Self {
        json(["error": message], status: status)
    }

    var header: Data {
        let phrase = Self.phrases[status] ?? "Error"
        var lines = ["HTTP/1.1 \(status) \(phrase)", "Connection: close",
                     "Access-Control-Allow-Origin: *", "Access-Control-Allow-Methods: GET, POST, OPTIONS",
                     "Access-Control-Allow-Headers: Content-Type", "Cache-Control: no-store"]
        if status == 204 {
            lines.append("Access-Control-Allow-Private-Network: true")
        } else {
            lines += ["Content-Type: application/json", "Content-Length: \(body.count)"]
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    private static let phrases = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden",
                                  404: "Not Found", 409: "Conflict", 410: "Gone", 411: "Length Required",
                                  413: "Payload Too Large", 500: "Internal Server Error"]
}

private struct BridgeHTTPParser {
    static let headerLimit = 16 * 1024
    static let bodyLimit = 1024 * 1024
    static let delimiter = Data([13, 10, 13, 10])
    static let badRequest = BridgeHTTPResponse.error(400, "请求格式无效")
    static let tooLarge = BridgeHTTPResponse.error(413, "请求头或请求体超出大小限制")

    let port: UInt16
    private var buffer = Data()
    private var head: (method: String, target: String, length: Int)?
    init(port: UInt16) { self.port = port }

    mutating func append(_ bytes: Data) throws -> BridgeHTTPRequest? {
        if head == nil {
            let scanFrom = max(0, buffer.count - 3)
            buffer.append(bytes)
            guard let end = buffer.range(of: Self.delimiter, in: scanFrom..<buffer.count) else {
                if buffer.count >= Self.headerLimit { throw Self.tooLarge }
                return nil
            }
            guard end.upperBound <= Self.headerLimit else { throw Self.tooLarge }
            head = try parseHead(buffer.prefix(end.lowerBound))
            buffer.removeFirst(end.upperBound)
        } else {
            buffer.append(bytes)
        }
        guard let head, buffer.count >= head.length else { return nil }
        // 每条连接只处理一条请求，不把多余字节解释为另一条请求。
        return BridgeHTTPRequest(method: head.method, target: head.target, body: Data(buffer.prefix(head.length)))
    }

    private func parseHead(_ bytes: Data) throws -> (String, String, Int) {
        // ISO-8859-1 保留头字段中的非 ASCII 字节；请求行及字段名另作严格校验。
        let text = String(decoding: bytes.map { UInt16($0) }, as: UTF16.self)
        let lines = text.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard request.count == 3, Self.isToken(request[0]), request[2] == "HTTP/1.1",
              request[1].hasPrefix("/"), !request[1].hasPrefix("//"), !request[1].contains("#"),
              request[1].utf8.allSatisfy({ (33...126).contains($0) }) else { throw Self.badRequest }
        var hosts: [String] = [], lengths: [String] = []
        var hasTransferEncoding = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), Self.isToken(line[..<colon]) else { throw Self.badRequest }
            let rawValue = line[line.index(after: colon)...]
            guard rawValue.unicodeScalars.allSatisfy({ $0.value == 9 || ($0.value >= 32 && $0.value != 127) })
            else { throw Self.badRequest }
            let value = rawValue.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            switch line[..<colon].lowercased() {
            case "host": hosts.append(value.lowercased())
            case "content-length": lengths.append(value)
            case "transfer-encoding": hasTransferEncoding = true
            default: break
            }
        }
        guard hosts.count == 1, ["127.0.0.1:\(port)", "localhost:\(port)"].contains(hosts[0]) else {
            throw BridgeHTTPResponse.error(403, "只允许通过本机地址连接 Figma 桥接")
        }
        guard !hasTransferEncoding, lengths.count <= 1 else { throw Self.badRequest }
        if let value = lengths.first {
            guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) else { throw Self.badRequest }
            let digits = value.drop(while: { $0 == "0" })
            let length = digits.isEmpty ? 0 : Int(digits)
            guard let length, length <= Self.bodyLimit else { throw Self.tooLarge }
            return (String(request[0]), String(request[1]), length)
        }
        if request[0] == "POST" { throw BridgeHTTPResponse.error(411, "请求缺少 Content-Length") }
        return (String(request[0]), String(request[1]), 0)
    }

    private static func isToken(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                || "!#$%&'*+-.^_`|~".utf8.contains(byte)
        }
    }
}

@MainActor final class BridgeHTTPConnection {
    private let connection: NWConnection
    private let idleTimeout: Duration
    private var parser: BridgeHTTPParser
    private var timer: Task<Void, Never>?
    private var closed = false
    private let onClose: () -> Void
    private let respond: (BridgeHTTPRequest, BridgeHTTPConnection) -> Void

    init(_ connection: NWConnection, port: UInt16, idleTimeout: Duration,
         onClose: @escaping () -> Void, respond: @escaping (BridgeHTTPRequest, BridgeHTTPConnection) -> Void) {
        self.connection = connection
        self.idleTimeout = idleTimeout
        self.onClose = onClose
        self.respond = respond
        parser = BridgeHTTPParser(port: port)
    }

    deinit { connection.cancel(); timer?.cancel() }

    func start() {
        connection.start(queue: .main)
        resetTimer()
        receive()
    }

    func close() {
        guard !closed else { return }
        closed = true
        timer?.cancel()
        connection.cancel()
        onClose()
    }

    private func resetTimer() {
        timer?.cancel()
        timer = Task { [weak self, idleTimeout] in
            do { try await Task.sleep(for: idleTimeout) } catch { return }
            self?.close()
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: BridgeHTTPParser.headerLimit) { [weak self] data, _, eof, error in
            Task { @MainActor in self?.received(data, eof: eof, failed: error != nil) }
        }
    }

    private func received(_ data: Data?, eof: Bool, failed: Bool) {
        guard !closed else { return }
        if failed { close(); return }
        do {
            if let data, !data.isEmpty {
                resetTimer()
                if let request = try parser.append(data) {
                    respond(request, self)
                    return
                }
            }
            if eof { send(BridgeHTTPParser.badRequest) } else { receive() }
        } catch let response as BridgeHTTPResponse {
            send(response)
        } catch {
            send(BridgeHTTPParser.badRequest)
        }
    }

    func send(_ response: BridgeHTTPResponse) {
        guard !closed else { return }
        resetTimer()
        connection.batch {
            connection.send(content: response.header, completion: .idempotent)
            connection.send(content: response.body.isEmpty ? nil : response.body, contentContext: .finalMessage,
                            isComplete: true, completion: .contentProcessed { [weak self] _ in
                Task { @MainActor in self?.close() }
            })
        }
    }
}
