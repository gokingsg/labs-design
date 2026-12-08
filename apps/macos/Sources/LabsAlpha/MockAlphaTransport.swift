import Foundation
import LabsGraphCore

/// 回放传输：读取夹具目录（默认 `tests/fixtures/alpha/`）里的 JSON，按工作流 id 回放结果。
/// 返回的结果一律 `mock = true`，不得当作真实平台输出（docs/19 D6、AGENTS 硬规则 4）。
/// 夹具格式见 `tests/fixtures/alpha/README.md`。
public final class MockAlphaTransport: AlphaTransport, @unchecked Sendable {
    public var producesMockResults: Bool { true }
    public struct Call: Equatable, Sendable {
        public var operation: String
        public var workflowId: String?
        public var input: [String: JSONValue]
    }

    private let fixtures: [String: [String: JSONValue]]
    private let lock = NSLock()
    private var recorded: [Call] = []

    /// 已发生的调用，供测试断言执行器传给平台的输入。
    public var calls: [Call] { lock.lock(); defer { lock.unlock() }; return recorded }

    public init(fixtures: [String: [String: JSONValue]]) { self.fixtures = fixtures }

    /// 读取目录下所有 `*.json`；每个文件描述一个工作流。
    public convenience init(directory: URL) throws {
        var table: [String: [String: JSONValue]] = [:]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            guard let object = try JSONValue.parse(Data(contentsOf: file)).objectValue,
                  let id = object["workflowId"]?.stringValue else {
                throw AlphaError.invalidFixture("\(file.lastPathComponent) 缺少 workflowId")
            }
            table[id] = object
        }
        self.init(fixtures: table)
    }

    private func record(_ operation: String, _ workflowId: String?, _ input: [String: JSONValue] = [:]) {
        lock.lock(); recorded.append(Call(operation: operation, workflowId: workflowId, input: input)); lock.unlock()
    }

    private func events(for fixture: [String: JSONValue]) -> [AlphaStreamEvent]? {
        if let stream = fixture["stream"]?.arrayValue {
            return stream.map { AlphaStreamEvent(name: $0["event"]?.stringValue ?? "", data: $0["data"] ?? .null, mock: true) }
        }
        if let run = fixture["run"] { return [AlphaStreamEvent(name: "workflow.completed", data: run, mock: true)] }
        return nil
    }

    public func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult {
        record("run", workflowId, input)
        guard let fixture = fixtures[workflowId] else { throw AlphaError.noFixture(workflowId: workflowId, operation: "run") }
        if let run = fixture["run"] { return AlphaRunResult(json: run, mock: true) }
        var requestId: String?
        for event in events(for: fixture) ?? [] {
            requestId = requestId ?? event.data["request_id"]?.stringValue
            if let result = event.terminalResult(requestId: requestId, mock: true) { return result }
        }
        throw AlphaError.noFixture(workflowId: workflowId, operation: "run")
    }

    public func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> {
        record("runStream", workflowId, input)
        let events = fixtures[workflowId].flatMap(events(for:))
        return AsyncThrowingStream { continuation in
            guard let events else {
                continuation.finish(throwing: AlphaError.noFixture(workflowId: workflowId, operation: "runStream"))
                return
            }
            for event in events {
                continuation.yield(event)
                if event.terminalResult(requestId: nil, mock: true) != nil { break }
            }
            continuation.finish()
        }
    }

    public func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String {
        record("upload", workflowId, ["file": .string(file.lastPathComponent)])
        guard let fileId = fixtures[workflowId]?["upload"]?["fileId"]?.stringValue else {
            throw AlphaError.noFixture(workflowId: workflowId, operation: "upload")
        }
        return fileId
    }

    public func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
        record("download", workflowId, ["fileId": .string(fileId)])
        let candidates = workflowId.flatMap { fixtures[$0].map { [$0] } } ?? Array(fixtures.values)
        for fixture in candidates {
            guard let entry = fixture["files"]?[fileId] else { continue }
            guard let base64 = entry["base64"]?.stringValue, let data = Data(base64Encoded: base64) else {
                throw AlphaError.invalidFixture("文件 \(fileId) 的 base64 无效")
            }
            return (data, entry["mime"]?.stringValue ?? "application/octet-stream")
        }
        throw AlphaError.fileNotFound(fileId: fileId)
    }

    public func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus {
        record("access", workflowId)
        guard let raw = fixtures[workflowId]?["access"]?.stringValue else { return .unreachable }
        return AlphaAccessStatus(rawValue: raw) ?? .unreachable
    }
}
