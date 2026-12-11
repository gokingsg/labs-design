import Foundation
import Network

/// 仅在用户发送图层时启动的本机桥接（docs/23 §3.1）。
@MainActor public final class LocalFigmaBridge: FigmaBridge {
    public enum Event: Equatable, Sendable {
        case taken(id: String)
        case succeeded(id: String, nodeCounts: [CaptureViewport: Int])
        case failed(id: String, reason: String)
    }

    /// 主 actor 上回报领取及最终结果；以 `enqueue` 返回的 id 对应界面记录。
    public var onEvent: ((Event) -> Void)?
    public var onStateChange: ((FigmaBridgeState) -> Void)?
    public private(set) var state: FigmaBridgeState = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }

    private struct Identity: Codable, Equatable {
        let id: String
        let requestId: String
        let serverId: String
    }

    private struct Job {
        var identity: Identity
        let title: String
        let file: URL
        let widths: Set<CaptureViewport>
        var started = false
    }

    private struct LayerMetadata: Decodable {
        struct View: Decodable {}
        let format: String
        let views: [String: View]?
    }

    private struct Completion: Decodable {
        struct ImportedView: Decodable {
            let size: String
            let frameId: String
            let nodeCount: Int
        }
        let success: Bool
        let imports: [ImportedView]
        let error: String?
    }

    private let ports: ClosedRange<UInt16>
    private let pollTimeout: Duration
    private let idleTimeout: Duration
    private var listener: NWListener?
    private var boundPort: UInt16?
    private var connections: [UUID: BridgeHTTPConnection] = [:]
    private var pollTimer: Task<Void, Never>?
    private var serverId = UUID().uuidString
    private var job: Job?
    private var completed: Identity?

    public convenience init() { self.init(ports: 9537...9546) }

    // 测试可缩短时限或选用登记范围的子集。
    init(ports: ClosedRange<UInt16>, pollTimeout: Duration = .seconds(8), idleTimeout: Duration = .seconds(10)) {
        self.ports = ports
        self.pollTimeout = pollTimeout
        self.idleTimeout = idleTimeout
    }

    deinit { listener?.cancel(); pollTimer?.cancel() }

    /// 启动异步绑定。端口就绪或耗尽时通过 `state` 和 `onStateChange` 通知。
    public func start() throws {
        guard listener == nil else { return }
        serverId = UUID().uuidString
        if let previous = job?.identity {
            job?.identity = Identity(id: previous.id, requestId: previous.requestId, serverId: serverId)
        }
        try open(from: ports.lowerBound)
        if case .failed = state { state = .stopped }
    }

    private func open(from firstPort: UInt16) throws {
        do {
            for port in firstPort...ports.upperBound {
                do {
                    try bind(port: port)
                    return
                } catch NWError.posix(.EADDRINUSE) {
                    continue
                }
            }
        } catch {
            let message = "无法启动本机 Figma 桥接服务。"
            state = .failed(message)
            throw CaptureError.io(message)
        }
        throw portsOccupied()
    }

    private func portsOccupied() -> CaptureError {
        let message = "本机端口 \(ports.lowerBound)–\(ports.upperBound) 均被占用，无法连接 Figma 插件。"
        state = .failed(message)
        return .io(message)
    }

    private func bind(port: UInt16) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let candidate = try NWListener(using: parameters)
        // NWListener 异步绑定；回调在指定的主队列按序更新状态。
        candidate.stateUpdateHandler = { [weak self, weak candidate] update in
            MainActor.assumeIsolated {
                guard let self, let candidate, self.listener === candidate else { return }
                switch update {
                case .ready:
                    self.boundPort = port
                    self.state = .listening(port: port)
                case .failed(let error), .waiting(let error):
                    self.bindFailed(candidate, port: port, error: error)
                default: break
                }
            }
        }
        candidate.newConnectionHandler = { [weak self, weak candidate] socket in
            MainActor.assumeIsolated {
                guard let self, let candidate, self.listener === candidate else { socket.cancel(); return }
                self.accept(socket, port: port)
            }
        }
        listener = candidate
        candidate.start(queue: .main)
    }

    private func bindFailed(_ candidate: NWListener, port: UInt16, error: NWError) {
        if boundPort != nil {
            reset()
            state = .failed("本机 Figma 桥接服务已断开，请重新发送。")
            return
        }
        candidate.cancel()
        listener = nil
        if error == .posix(.EADDRINUSE) {
            if port < ports.upperBound { try? open(from: port + 1) }
            else { _ = portsOccupied() }
        } else {
            state = .failed("无法启动本机 Figma 桥接服务。")
        }
    }

    public func stop() {
        reset()
        state = .stopped
    }

    private func reset() {
        listener?.cancel()
        listener = nil
        boundPort = nil
        pollTimer?.cancel()
        pollTimer = nil
        let active = connections.values
        connections.removeAll()
        for connection in active { connection.close() }
        job = nil
        completed = nil
    }

    public func enqueue(captureFolder: URL, title: String) throws -> String {
        let file = captureFolder.appendingPathComponent(CaptureLayout.figmaImportFile)
        guard let data = try? Data(contentsOf: file),
              let metadata = try? JSONDecoder().decode(LayerMetadata.self, from: data),
              metadata.format == "labs-figma-capture/1" else {
            throw CaptureError.io("抓取记录缺少可导入的图层文件，请重新抓取。")
        }
        let id = UUID().uuidString
        let widths = Set((metadata.views ?? [:]).keys.compactMap(CaptureViewport.init(rawValue:)))
        job = Job(identity: Identity(id: id, requestId: UUID().uuidString, serverId: serverId),
                  title: title, file: file, widths: widths)
        completed = nil
        return id
    }

    private func accept(_ socket: NWConnection, port: UInt16) {
        let key = UUID()
        let connection = BridgeHTTPConnection(socket, port: port, idleTimeout: idleTimeout, onClose: { [weak self] in
            self?.connections[key] = nil
        }, respond: { [weak self] request, connection in
            self?.respond(to: request, on: connection, port: port)
        })
        connections[key] = connection
        connection.start()
    }

    private func respond(to request: BridgeHTTPRequest, on connection: BridgeHTTPConnection, port: UInt16) {
        if request.method == "OPTIONS" {
            connection.send(.init(status: 204, body: Data()))
            return
        }
        guard let url = URLComponents(string: request.target) else {
            connection.send(.error(400, "请求地址无效")); return
        }
        func parameter(_ name: String) -> String? {
            let values = url.queryItems?.filter { $0.name == name } ?? []
            return values.count == 1 ? values[0].value : nil
        }
        switch (request.method, url.percentEncodedPath) {
        case ("GET", "/api/server-info"):
            connection.send(.json(["appId": "labs-design", "name": "Labs Design",
                                   "protocol": "labs-figma-bridge/1", "serverId": serverId]))
        case ("GET", "/api/pending"):
            let pending = job.map { ["id": $0.identity.id, "requestId": $0.identity.requestId,
                                     "serverId": $0.identity.serverId, "title": $0.title] }
            connection.send(.json(["pending": pending.map { $0 as Any } ?? NSNull()]))
            recordPoll(port: port, version: parameter("plugin"))
        case ("GET", let path) where path.hasPrefix("/api/captures/"):
            let id = path.dropFirst("/api/captures/".count)
            guard !id.isEmpty, !id.contains("/") else {
                connection.send(.error(404, "没有此功能")); return
            }
            guard let job, id.removingPercentEncoding == job.identity.id, parameter("requestId") == job.identity.requestId else {
                connection.send(.error(409, "该导入任务已失效")); return
            }
            sendCapture(job, on: connection)
        case ("POST", "/api/sync-start"), ("POST", "/api/sync-done"):
            sync(request, path: url.percentEncodedPath, on: connection)
        default:
            connection.send(.error(404, "没有此功能"))
        }
    }

    private func recordPoll(port: UInt16, version: String?) {
        pollTimer?.cancel()
        pollTimer = Task { [weak self, pollTimeout] in
            do { try await Task.sleep(for: pollTimeout) } catch { return }
            self?.state = .listening(port: port)
        }
        state = .connected(port: port, pluginVersion: version)
    }

    private func sendCapture(_ job: Job, on connection: BridgeHTTPConnection) {
        // 大图层文件按需在后台读取，不在排队时保留字节。
        let read = Task.detached { [file = job.file] in
            do { return BridgeHTTPResponse(status: 200, body: try Data(contentsOf: file)) }
            catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
                return .error(410, "抓取记录已被删除")
            } catch { return .error(500, "无法读取抓取记录") }
        }
        Task { [weak self, weak connection] in
            let response = await read.value
            guard let self, let connection else { return }
            guard self.job?.identity == job.identity else {
                connection.send(.error(409, "该导入任务已失效")); return
            }
            connection.send(response)
        }
    }

    private func sync(_ request: BridgeHTTPRequest, path: String, on connection: BridgeHTTPConnection) {
        let decoder = JSONDecoder()
        guard (try? JSONSerialization.jsonObject(with: request.body)) is [String: Any] else {
            connection.send(.error(400, "请求 JSON 无效")); return
        }
        let identity = try? decoder.decode(Identity.self, from: request.body)
        let isStart = path == "/api/sync-start"
        // 回报响应丢失时，同一任务可重试确认，但不能重复发事件；新排队即作废。
        if !isStart, let completed, identity == completed {
            connection.send(.json(["ok": true])); return
        }
        guard let current = job, identity == current.identity, isStart ? !current.started : current.started else {
            connection.send(.json(["ok": false])); return
        }
        if isStart {
            job?.started = true
            connection.send(.json(["ok": true]))
            onEvent?(.taken(id: current.identity.id))
            return
        }
        guard let result = try? decoder.decode(Completion.self, from: request.body) else {
            connection.send(.error(400, "导入结果格式无效")); return
        }
        var counts: [CaptureViewport: Int] = [:]
        for item in result.imports where item.nodeCount > 0 {
            if let width = CaptureViewport(rawValue: item.size), current.widths.contains(width) {
                counts[width] = max(counts[width] ?? 0, item.nodeCount)
            }
        }
        completed = current.identity
        job = nil
        let id = current.identity.id
        connection.send(.json(["ok": true]))
        if result.success, !current.widths.isEmpty, counts.count == current.widths.count {
            onEvent?(.succeeded(id: id, nodeCounts: counts))
        } else {
            let reason = result.error.flatMap { $0.isEmpty ? nil : String($0.prefix(1000)) }
            onEvent?(.failed(id: id, reason: reason ?? "插件没有返回完整画板，请重试。"))
        }
    }
}
