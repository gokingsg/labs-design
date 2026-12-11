import Darwin
import Foundation
import LabsWebsiteCore

/// 网站助手只调用已安装的 pi，不读取其配置或凭据。
final class PiAgentRunner: WebsiteAgentRunning {
    private let environment: [String: String]
    private let candidates: [String]?
    private let homeDirectory: URL

    init(environment: [String: String] = ProcessInfo.processInfo.environment,
         candidates: [String]? = nil, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.environment = environment
        self.candidates = candidates
        self.homeDirectory = homeDirectory
    }

    func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply {
        guard !Task.isCancelled else { throw PiRunError.cancelled }
        let model = model ?? ""
        guard model.utf8.count <= WebsiteAgentLimits.model, model.utf8.allSatisfy({
            switch $0 {
            case 48...57, 65...90, 97...122, 95, 46, 58, 47, 45: true // [A-Za-z0-9_.:/-]
            default: false
            }
        }) else { throw WebsiteAgentError(.invalidRequest, "模型名称无效。") }

        let binary = try resolveBinary()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("labs-pi-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { throw PiRunError.launch }
        defer { try? FileManager.default.removeItem(at: directory) }

        let arguments = ["--print", "--mode", "json", "--no-session", "--no-tools", "--no-extensions", "--no-skills",
                         "--no-mcp", "--no-prompt-templates", "--no-context-files", "--no-themes", "--no-approve",
                         "--offline", "--thinking", "off", "--system-prompt", prompt.system]
            + (model.isEmpty ? [] : ["--model", model])
        var childEnvironment = environment
        childEnvironment["PATH"] = [binary.deletingLastPathComponent().path, environment["PATH"] ?? "", "/usr/bin", "/bin"]
            .filter { !$0.isEmpty }.joined(separator: ":")
        let child = PiChild(binary: binary, arguments: arguments, environment: childEnvironment, directory: directory,
                            input: Data(prompt.user.utf8))
        return try await withTaskCancellationHandler {
            let reply = try await child.run(timeout: timeout)
            guard !Task.isCancelled else { throw PiRunError.cancelled }
            return reply
        } onCancel: {
            child.cancel()
        }
    }

    func resolveBinary() throws -> URL {
        func firstExecutable(_ paths: [String]) -> URL? {
            for path in paths where path.hasPrefix("/") {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
                   FileManager.default.isExecutableFile(atPath: path) {
                    return URL(fileURLWithPath: path)
                }
            }
            return nil
        }
        if let candidates {
            if let binary = firstExecutable(candidates) { return binary }
        } else {
            let pathCandidates = (environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }
                .map { "\($0)/pi" }
            let paths = [environment["LABS_PI_BINARY"] ?? ""] + pathCandidates
                + [homeDirectory.appendingPathComponent(".local/bin/pi").path, "/opt/homebrew/bin/pi", "/usr/local/bin/pi"]
            if let binary = firstExecutable(paths) { return binary }
            let root = homeDirectory.appendingPathComponent(".nvm/versions/node", isDirectory: true)
            let versions = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            let nvmCandidates = Self.nvmCandidates(versions)
            if let binary = firstExecutable(nvmCandidates) { return binary }
        }
        throw PiRunError.notInstalled
    }

    static func nvmCandidates(_ versions: [URL]) -> [String] {
        versions.filter { $0.lastPathComponent.range(of: #"\Av[0-9]+\.[0-9]+\.[0-9]+\z"#, options: .regularExpression) != nil }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
            .map { $0.appendingPathComponent("bin/pi").path }
    }
}

private enum PiRunError {
    static let notInstalled = WebsiteAgentError(.notInstalled, "没有找到本机 Pi。请先安装并登录 Pi，或为 Labs Design 配置 LABS_PI_BINARY。")
    static let notSignedIn = WebsiteAgentError(.notSignedIn, "Pi 尚无可用模型或登录已失效。请先在 Pi 中配置模型并登录。")
    static let timedOut = WebsiteAgentError(.timedOut, "Pi 生成超时。请检查模型连接后重试。")
    static let launch = WebsiteAgentError(.failed, "无法启动本机 Pi。请检查 Pi 与 Node.js 的安装。")
    static let failed = WebsiteAgentError(.failed, "Pi 未完成本次请求。请检查所选模型和网络连接。")
    static let empty = WebsiteAgentError(.empty, "Pi 没有返回可读取的内容。")
    static let oversized = WebsiteAgentError(.failed, "Pi 返回内容太多，已停止本次生成。")
    static let cancelled = WebsiteAgentError(.cancelled, "已取消。")

    static func classify(_ diagnostic: String) -> WebsiteAgentError {
        if diagnostic.range(of: #"no (?:(?:available|configured)\s+)?models?\b|api[ _-]?key|credentials|\b401\b|authentication|unauthorized"#,
                            options: [.regularExpression, .caseInsensitive]) != nil { return notSignedIn }
        if diagnostic.range(of: #"\b(?:timed out|timeout)\b"#,
                            options: [.regularExpression, .caseInsensitive]) != nil { return timedOut }
        return failed
    }
}

/// 每次调用独立持有一个子进程。所有可变状态及描述符操作只在 queue 上访问。
private final class PiChild: @unchecked Sendable {
    private static let outputLimit = 2_000_000
    private static let errorLimit = 8 * 1024

    private let queue = DispatchQueue(label: "labs.website.pi")
    private let process = Process()
    private let stdin = Pipe()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private let input: Data
    private var inputOffset = 0
    private var output = Data()
    private var errors = Data()
    private var writer: DispatchSourceWrite?
    private var outputReader: DispatchSourceRead?
    private var errorReader: DispatchSourceRead?
    private var timer: DispatchSourceTimer?
    private var escalation: DispatchWorkItem?
    private var continuation: CheckedContinuation<WebsiteAgentReply, Error>?
    private var stopReason: WebsiteAgentError?
    private var exitStatus: Int32?
    private var launched = false

    init(binary: URL, arguments: [String], environment: [String: String], directory: URL, input: Data) {
        self.input = input
        process.executableURL = binary
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
    }

    func run(timeout: Duration) async throws -> WebsiteAgentReply {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.start(timeout: timeout)
            }
        }
    }

    func cancel() { queue.async { self.stop(PiRunError.cancelled) } }

    private func start(timeout: Duration) {
        if let stopReason { return finish(.failure(stopReason)) }
        guard timeout > .zero else { return finish(.failure(PiRunError.timedOut)) }
        let inputHandle = stdin.fileHandleForWriting
        let outputHandle = stdout.fileHandleForReading
        let errorHandle = stderr.fileHandleForReading
        // 对端早退时只处理 EPIPE，不让 SIGPIPE 结束宿主进程。
        guard [inputHandle, outputHandle, errorHandle].allSatisfy({ fcntl($0.fileDescriptor, F_SETFL, O_NONBLOCK) != -1 }),
              fcntl(inputHandle.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            return finish(.failure(PiRunError.launch))
        }
        process.terminationHandler = { [weak self] child in
            let status = child.terminationStatus
            guard let self else { return }
            self.queue.async { self.didExit(status) }
        }
        let parts = timeout.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + min(seconds, 1e9))
        timer.setEventHandler { self.stop(PiRunError.timedOut) }
        self.timer = timer
        timer.activate()
        do {
            try process.run()
            launched = true
        } catch { return finish(.failure(PiRunError.launch)) }

        outputReader = makeReader(outputHandle, isOutput: true)
        errorReader = makeReader(errorHandle, isOutput: false)
        if input.isEmpty {
            try? inputHandle.close()
        } else {
            let source = DispatchSource.makeWriteSource(fileDescriptor: inputHandle.fileDescriptor, queue: queue)
            source.setEventHandler { self.writeInput(inputHandle.fileDescriptor) }
            source.setCancelHandler { try? inputHandle.close() }
            writer = source
            source.activate()
        }
    }

    private func writeInput(_ fd: Int32) {
        let count = input.withUnsafeBytes { bytes in
            Darwin.write(fd, bytes.baseAddress!.advanced(by: inputOffset), min(bytes.count - inputOffset, 16 * 1024))
        }
        if count > 0 { inputOffset += count }
        else if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
        if count <= 0 || inputOffset == input.count { writer?.cancel(); writer = nil }
    }

    private func makeReader(_ handle: FileHandle, isOutput: Bool) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: handle.fileDescriptor, queue: queue)
        source.setEventHandler { self.readChunk(handle.fileDescriptor, isOutput: isOutput) }
        source.setCancelHandler { try? handle.close() }
        source.activate()
        return source
    }

    private func readChunk(_ fd: Int32, isOutput: Bool) {
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
        if count < 0 { return stop(PiRunError.failed) }
        if count == 0 {
            if isOutput { outputReader?.cancel(); outputReader = nil }
            else { errorReader?.cancel(); errorReader = nil }
            return completeIfReady()
        }
        if isOutput {
            guard output.count + count <= Self.outputLimit else { return stop(PiRunError.oversized) }
            output.append(contentsOf: buffer.prefix(count))
        } else {
            errors.append(contentsOf: buffer.prefix(count))
            if errors.count > Self.errorLimit { errors.removeFirst(errors.count - Self.errorLimit) }
        }
    }

    private func didExit(_ status: Int32) {
        exitStatus = status
        writer?.cancel(); writer = nil
        completeIfReady()
    }

    private func stop(_ error: WebsiteAgentError) {
        guard stopReason == nil else { return }
        stopReason = error
        guard continuation != nil else { return }
        cancelIO()
        guard launched, exitStatus == nil else { return finish(.failure(error)) }
        if process.isRunning { process.terminate() }
        let killIfRunning = DispatchWorkItem { [weak self] in
            guard let self, self.process.isRunning else { return }
            Darwin.kill(self.process.processIdentifier, SIGKILL)
        }
        escalation = killIfRunning
        queue.asyncAfter(deadline: .now() + .seconds(2), execute: killIfRunning)
    }

    private func completeIfReady() {
        guard let exitStatus, continuation != nil else { return }
        if let stopReason { return finish(.failure(stopReason)) }
        guard outputReader == nil, errorReader == nil else { return }
        finish(reply(exitStatus: exitStatus))
    }

    private func finish(_ result: Result<WebsiteAgentReply, Error>) {
        cancelIO()
        timer?.cancel(); timer = nil
        escalation?.cancel(); escalation = nil
        process.terminationHandler = nil
        let pending = continuation
        continuation = nil
        pending?.resume(with: result)
    }

    private func cancelIO() {
        writer?.cancel(); writer = nil
        outputReader?.cancel(); outputReader = nil
        errorReader?.cancel(); errorReader = nil
    }

    private func reply(exitStatus: Int32) -> Result<WebsiteAgentReply, Error> {
        let diagnostic = String(decoding: errors, as: UTF8.self)
        if exitStatus != 0 {
            return .failure(PiRunError.classify(diagnostic + "\n" + String(decoding: output, as: UTF8.self)))
        }
        // 从末尾向前取行，不为每个流式事件同时保留一份切片。
        var unread = output
        while !unread.isEmpty {
            let line: Data
            if let newline = unread.lastIndex(of: 0x0A) {
                line = unread[unread.index(after: newline)...]
                unread = unread[..<newline]
            } else {
                line = unread
                unread = Data()
            }
            guard !line.isEmpty, let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  event["type"] as? String == "message_end",
                  let message = event["message"] as? [String: Any], message["role"] as? String == "assistant" else { continue }
            let error = message["errorMessage"] as? String ?? ""
            if message["stopReason"] as? String == "error" || !error.isEmpty {
                return .failure(PiRunError.classify(error + "\n" + diagnostic))
            }
            let text = (message["content"] as? [Any] ?? []).compactMap { part -> String? in
                guard let part = part as? [String: Any], part["type"] as? String == "text" else { return nil }
                return part["text"] as? String
            }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return .failure(PiRunError.empty) }
            return .success(WebsiteAgentReply(text: text, model: message["model"] as? String ?? "Pi"))
        }
        return .failure(PiRunError.empty)
    }
}
