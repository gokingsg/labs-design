import Foundation
import LabsGraphCore

/// 真实 Alpha 传输（PC04）。端点与请求形状严格照搬 node-canvas：
/// - 令牌路径：`server/index.js` 的 `alphaFetch`（`Authorization: Bearer`）、`alphaStreamRun`、
///   `uploadImage`、文件代理（主令牌失败换令牌重试一次）、`checkAlphaToken`；
/// - 账号路径：`server/alpha-session.js` 的 `fetchFor`（cookie `session=`、webapi 端点、
///   访问检查、401 失效、文件下载的手动重定向校验）；
/// - SSE 解析与终止：`server/workflow-stream.js`（见 `SSEParser` 与契约 `terminalResult`）。
///
/// 本类型产生的结果 `mock = false`（真实平台输出）；错误一律中文且不含令牌/会话原文。
public struct URLSessionAlphaTransport: AlphaTransport, @unchecked Sendable {
    /// 平台地址，对应 index.js `CONF.base`（默认 https://ai.insea.io，去掉结尾斜杠）。
    public var base: URL
    public var session: URLSession
    /// 账号会话；`.account` 凭证必须提供（对应 alpha-session.js 单例）。
    public var accountSession: AlphaSession?
    /// 下载重试用的备选凭证（对应文件代理的「换令牌重试一次」：M1/M2 令牌互换）。
    public var alternateCredential: @Sendable () -> AlphaCredential?

    /// 流式运行总时限，对应 `alphaStreamRun` 的 20 分钟。
    public var runTimeout: TimeInterval = 20 * 60
    /// 上传/下载时限，对应 alpha-session.js `fetchFor` 的 120 秒。
    public var requestTimeout: TimeInterval = 120
    /// 访问检查时限，对应 `checkAlphaToken` / `resolveAccess` 的 10 秒。
    public var accessTimeout: TimeInterval = 10

    public init(base: URL = URL(string: "https://ai.insea.io")!,
                session: URLSession? = nil,
                accountSession: AlphaSession? = nil,
                alternateCredential: @escaping @Sendable () -> AlphaCredential? = { nil }) {
        var baseString = base.absoluteString
        while baseString.hasSuffix("/") { baseString.removeLast() }
        self.base = URL(string: baseString)!
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForResource = runTimeout
            self.session = URLSession(configuration: configuration)
        }
        self.accountSession = accountSession
        self.alternateCredential = alternateCredential
    }

    /// 手动重定向用的会话（账号路径下载文件：先拿到 location，校验后再跟随）。
    private var noRedirectSession: URLSession {
        URLSession(configuration: session.configuration, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    // MARK: - run / runStream

    public func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult {
        let request = try await buildRunRequest(workflowId: workflowId, input: input, credential: credential)
        let (bytes, http) = try await openBytes(request)
        // alpha-session.js fetchFor：账号路径的 401 是访问错误（会话已失效），不是运行失败。
        if http.statusCode == 401, case .account = credential {
            expireIfAccount(credential)
            throw AlphaTransportError.access(.accountExpired)
        }
        // workflow-stream.js：非 2xx → {status:'failed', error:{message}}
        guard (200..<300).contains(http.statusCode) else {
            let body = try await collect(bytes)
            let message = (try? JSONValue.parse(body))?["error"]?["message"]?.stringValue ?? "HTTP \(http.statusCode)"
            return AlphaRunResult(status: .failed, errorMessage: message, mock: false)
        }
        // workflow-stream.js：非 SSE → body.data || body
        guard contentTypeIsSSE(http) else {
            let body = try await collect(bytes)
            let json = (try? JSONValue.parse(body)) ?? .null
            return AlphaRunResult(json: json["data"] ?? json, mock: false)
        }
        let outcome = try await consumeEventStream(bytes) { _ in }
        if let result = outcome.result { return result }
        // workflow-stream.js 末尾：未收到完成事件
        return AlphaRunResult(status: .aborted, requestId: outcome.requestId,
                              errorMessage: AlphaTransportError.streamEnded.description, mock: false)
    }

    public func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try await buildRunRequest(workflowId: workflowId, input: input, credential: credential)
                    let (bytes, http) = try await openBytes(request)
                    if http.statusCode == 401, case .account = credential {
                        expireIfAccount(credential)
                        throw AlphaTransportError.access(.accountExpired)
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        let body = try await collect(bytes)
                        let message = (try? JSONValue.parse(body))?["error"]?["message"]?.stringValue ?? "HTTP \(http.statusCode)"
                        throw AlphaTransportError.http(status: http.statusCode, detail: message)
                    }
                    guard contentTypeIsSSE(http) else {
                        // 平台直接返回 JSON 结果：合成一帧终止帧（行为与 MockAlphaTransport 一致）
                        let body = try await collect(bytes)
                        let json = (try? JSONValue.parse(body)) ?? .null
                        continuation.yield(AlphaStreamEvent(name: "workflow.completed", data: json["data"] ?? json))
                        continuation.finish()
                        return
                    }
                    let outcome = try await consumeEventStream(bytes) { continuation.yield($0) }
                    if outcome.result != nil { continuation.finish() }
                    else { continuation.finish(throwing: AlphaTransportError.streamEnded) }
                } catch {
                    continuation.finish(throwing: mapError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 构造 run 请求。令牌路径：`POST /api/workflows/<id>/run?stream=true`（alphaStreamRun）；
    /// 账号路径：先过访问检查，再 `POST /webapi/app/workflows/<id>/run/<version>?webapp=true&sse=true`（fetchFor）。
    private func buildRunRequest(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> URLRequest {
        let body = try JSONEncoder().encode(JSONValue.object(input))
        switch credential {
        case .token(let token):
            var request = URLRequest(url: url("api/workflows/\(workflowId)/run?stream=true"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = body
            request.timeoutInterval = runTimeout
            return request
        case .account:
            let snapshot = try activeSnapshot(credential)
            guard AlphaSession.validWorkflow(workflowId) else { throw AlphaTransportError.access(.accountDenied) }
            let access = await resolveAccountAccess(workflowId: workflowId, snapshot: snapshot, fresh: false)
            guard access.status == .accepted, let version = access.version else {
                throw AlphaTransportError.access(access.status)
            }
            var request = accountURLRequest("webapi/app/workflows/\(workflowId)/run/\(version)?webapp=true&sse=true",
                                            snapshot: snapshot, method: "POST", timeout: runTimeout)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            return request
        }
    }

    /// SSE 消费循环：逐帧回调；遇到终止帧返回结果；流结束返回 nil（requestId 照 workflow-stream.js 保留）。
    /// 注意不能用 `bytes.lines`：AsyncLineSequence 会丢弃空行，而 SSE 以空行成帧。
    /// 这里按字节手动切行，对应 workflow-stream.js 的 `pending += chunk; indexOf('\n')` 循环。
    private func consumeEventStream(_ bytes: URLSession.AsyncBytes,
                                    onEvent: (AlphaStreamEvent) -> Void) async throws -> (result: AlphaRunResult?, requestId: String?) {
        var parser = SSEParser()
        var line = Data()
        for try await byte in bytes {
            if Task.isCancelled { throw CancellationError() }
            if byte == 0x0A {   // '\n'
                if let event = parser.feed(line: String(decoding: line, as: UTF8.self)) {
                    onEvent(event)
                    if let result = event.terminalResult(requestId: parser.requestId, mock: false) {
                        return (result, parser.requestId)
                    }
                }
                line.removeAll(keepingCapacity: true)
            } else {
                line.append(byte)
            }
        }
        // workflow-stream.js 末尾：pending 里以 data: 开头的残余也要成帧
        if !line.isEmpty, let event = parser.feed(line: String(decoding: line, as: UTF8.self)) {
            onEvent(event)
            if let result = event.terminalResult(requestId: parser.requestId, mock: false) {
                return (result, parser.requestId)
            }
        }
        if let event = parser.finish() {
            onEvent(event)
            if let result = event.terminalResult(requestId: parser.requestId, mock: false) {
                return (result, parser.requestId)
            }
        }
        return (nil, parser.requestId)
    }

    // MARK: - upload（index.js `uploadImage` / alpha-session.js fetchFor upload 分支）

    public func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String {
        let data = try Data(contentsOf: file)
        let boundary = "LabsAlpha\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let mime = Self.mime(for: file)
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(file.lastPathComponent)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let request: URLRequest
        switch credential {
        case .token(let token):
            var built = URLRequest(url: url("api/workflows/\(workflowId)/upload"))
            built.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request = built
        case .account:
            let snapshot = try activeSnapshot(credential)
            guard AlphaSession.validWorkflow(workflowId) else { throw AlphaTransportError.access(.accountDenied) }
            let access = await resolveAccountAccess(workflowId: workflowId, snapshot: snapshot, fresh: false)
            guard access.status == .accepted else { throw AlphaTransportError.access(access.status) }
            request = accountURLRequest("webapi/app/workflows/\(workflowId)/upload?webapp=true",
                                        snapshot: snapshot, method: "POST", timeout: requestTimeout)
        }
        var final = request
        final.httpMethod = "POST"
        final.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        final.httpBody = body
        final.timeoutInterval = requestTimeout

        let (responseData, http) = try await send(final)
        if case .account = credential, http.statusCode == 401 {
            expireIfAccount(credential)
            throw AlphaTransportError.access(.accountExpired)
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(decoding: responseData.prefix(200), as: UTF8.self)
            throw AlphaTransportError.uploadFailed(status: http.statusCode, detail: detail)
        }
        let json = (try? JSONValue.parse(responseData)) ?? .null
        guard let fileId = json["data"]?["file_id"]?.stringValue ?? json["file_id"]?.stringValue else {
            throw AlphaTransportError.missingFileId
        }
        return fileId
    }

    // MARK: - download（index.js 文件代理 / alpha-session.js fetchFor file 分支）

    public func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
        switch credential {
        case .token(let token):
            let path = "api/files?id=\(fileId.escapedForQuery)"
            var request = URLRequest(url: url(path))
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = requestTimeout
            var (data, http) = try await send(request)
            // 文件按工作流隔离，拿错令牌会 401/404 —— 主令牌失败时换备选令牌重试一次（index.js 881–891）。
            if !(200..<300).contains(http.statusCode),
               case .token(let second)? = alternateCredential(), second != token {
                var retry = URLRequest(url: url(path))
                retry.setValue("Bearer \(second)", forHTTPHeaderField: "Authorization")
                retry.timeoutInterval = requestTimeout
                (data, http) = try await send(retry)
            }
            guard (200..<300).contains(http.statusCode) else {
                throw AlphaTransportError.http(status: http.statusCode, detail: "文件获取失败")
            }
            return (data, Self.mime(from: http))

        case .account:
            let snapshot = try activeSnapshot(credential)
            guard let workflowId, AlphaSession.validWorkflow(workflowId) else {
                throw AlphaTransportError.access(.accountDenied)
            }
            let request = accountURLRequest(
                "webapi/app/workflows/\(workflowId)/files?webapp=true&id=\(fileId.escapedForQuery)",
                snapshot: snapshot, method: "GET", timeout: requestTimeout)
            // fetchFor file 分支：手动重定向，校验目标为 https 且不携带用户名密码后再跟随。
            let (data, http) = try await sendWithManualRedirect(request)
            if http.statusCode == 401 {
                expireIfAccount(credential)
                throw AlphaTransportError.access(.accountExpired)
            }
            guard (200..<300).contains(http.statusCode) else {
                throw AlphaTransportError.http(status: http.statusCode, detail: "文件获取失败")
            }
            return (data, Self.mime(from: http))
        }
    }

    private func sendWithManualRedirect(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await noRedirectSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AlphaTransportError.invalidResponse("缺少 HTTP 响应") }
        if [301, 302, 303, 307, 308].contains(http.statusCode), let location = http.value(forHTTPHeaderField: "Location"),
           let target = URL(string: location, relativeTo: base)?.absoluteURL {
            guard target.scheme == "https", target.user == nil, target.password == nil else {
                throw AlphaTransportError.access(.unreachable)
            }
            var follow = URLRequest(url: target)
            follow.httpMethod = "GET"
            follow.timeoutInterval = requestTimeout
            let (followData, followResponse) = try await session.data(for: follow)
            guard let followHTTP = followResponse as? HTTPURLResponse else {
                throw AlphaTransportError.invalidResponse("缺少 HTTP 响应")
            }
            return (followData, followHTTP)
        }
        return (data, http)
    }

    // MARK: - access（index.js `checkAlphaToken` / alpha-session.js `resolveAccess`）

    public func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus {
        switch credential {
        case .token(let token):
            // checkAlphaToken：空 multipart 上传，平台在检查令牌后拒绝（不会上传数据，也不会启动工作流）。
            guard !token.isEmpty else { return .missing }
            let request: URLRequest
            let expectedCode: String
            let expectedStatus: Int
            if !workflowId.isEmpty {
                var built = URLRequest(url: url("api/workflows/\(workflowId)/upload"))
                built.httpMethod = "POST"
                let boundary = "LabsAlphaAccess\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
                built.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
                built.httpBody = Data("--\(boundary)--\r\n".utf8)
                request = built
                expectedStatus = 400; expectedCode = "BAD_MULTIPART_REQUEST"
            } else {
                request = URLRequest(url: url("api/files?id=__sea_canvas_access_check__"))
                expectedStatus = 404; expectedCode = "FILE_EXPIRED"
            }
            var final = request
            final.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            final.timeoutInterval = accessTimeout
            do {
                let (data, http) = try await send(final)
                let code = (try? JSONValue.parse(data))?["error"]?["code"]?.stringValue
                if http.statusCode == expectedStatus, code == expectedCode { return .accepted }
                if http.statusCode == 401 || http.statusCode == 403 { return .denied }
                return .unreachable
            } catch {
                return .unreachable
            }
        case .account:
            guard let snapshot = try? activeSnapshot(credential) else { return .accountExpired }
            return await resolveAccountAccess(workflowId: workflowId, snapshot: snapshot, fresh: true).status
        }
    }

    // MARK: - 账号路径（alpha-session.js）

    private func activeSnapshot(_ credential: AlphaCredential) throws -> AlphaSession.Snapshot {
        guard case .account(let session) = credential, let accountSession else {
            throw AlphaTransportError.access(.accountExpired)
        }
        let snapshot = accountSession.current
        guard snapshot.session == session, accountSession.isActive(snapshot) else {
            throw AlphaTransportError.access(.accountExpired)
        }
        return snapshot
    }

    private func expireIfAccount(_ credential: AlphaCredential) {
        guard case .account = credential, let accountSession else { return }
        accountSession.expire(accountSession.current)
    }

    private func accountURLRequest(_ path: String, snapshot: AlphaSession.Snapshot, method: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url(path))
        request.httpMethod = method
        // alpha-session.js `request`：删除 authorization，改写 cookie。
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        request.setValue("session=\(snapshot.session ?? "")", forHTTPHeaderField: "Cookie")
        request.timeoutInterval = timeout
        return request
    }

    /// resolveAccess + check 的 15 秒缓存。401 → 会话失效（expire）并返回 accountExpired。
    private func resolveAccountAccess(workflowId: String, snapshot: AlphaSession.Snapshot, fresh: Bool) async -> AlphaSession.ResolvedAccess {
        guard let accountSession, accountSession.isActive(snapshot) else {
            return AlphaSession.ResolvedAccess(status: .accountExpired, version: nil)
        }
        if !fresh, let cached = accountSession.cachedAccess(workflowId: workflowId) { return cached }
        let value = await performAccountAccess(workflowId: workflowId, snapshot: snapshot)
        accountSession.cacheAccess(workflowId: workflowId, value: value)
        return value
    }

    private func performAccountAccess(workflowId: String, snapshot: AlphaSession.Snapshot) async -> AlphaSession.ResolvedAccess {
        var request = accountURLRequest("webapi/app/workflows/\(workflowId)?webapp=true",
                                        snapshot: snapshot, method: "GET", timeout: accessTimeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, http) = try await send(request)
            if http.statusCode == 401 {
                accountSession?.expire(snapshot)
                return .init(status: .accountExpired, version: nil)
            }
            let body = (try? JSONValue.parse(data)) ?? .null
            if body["error"]?["code"]?.stringValue == "WORKFLOW_APP_DISABLED" {
                return .init(status: .webAppDisabled, version: nil)
            }
            if http.statusCode == 403 { return .init(status: .accountDenied, version: nil) }
            guard (200..<300).contains(http.statusCode) else { return .init(status: .unreachable, version: nil) }
            if let version = Self.latestVersion(body["versions"]?.arrayValue) {
                return .init(status: .accepted, version: version)
            }
            return .init(status: .noPublishedVersion, version: nil)
        } catch {
            return .init(status: .unreachable, version: nil)
        }
    }

    /// alpha-session.js `latestVersion`：过滤语义化版本号，按数字 id 降序取第一个。
    static func latestVersion(_ versions: [JSONValue]?) -> String? {
        guard let versions else { return nil }
        let published = versions.filter { item in
            guard let version = item["version"]?.stringValue else { return false }
            return version.range(of: #"^\d+(?:\.\d+){0,3}$"#, options: .regularExpression) != nil
        }.sorted { ($0["id"]?.doubleValue ?? 0) > ($1["id"]?.doubleValue ?? 0) }
        return published.first?["version"]?.stringValue
    }

    // MARK: - 基础工具

    private func url(_ path: String) -> URL { URL(string: "\(base.absoluteString)/\(path)")! }

    private func openBytes(_ request: URLRequest) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw AlphaTransportError.invalidResponse("缺少 HTTP 响应") }
            return (bytes, http)
        } catch { throw mapError(error) }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AlphaTransportError.invalidResponse("缺少 HTTP 响应") }
            return (data, http)
        } catch { throw mapError(error) }
    }

    private func collect(_ bytes: URLSession.AsyncBytes) async throws -> Data {
        var data = Data()
        do {
            for try await byte in bytes { data.append(byte) }
        } catch { throw mapError(error) }
        return data
    }

    private func contentTypeIsSSE(_ http: HTTPURLResponse) -> Bool {
        (http.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("text/event-stream")
    }

    func mapError(_ error: Error) -> Error {
        if error is AlphaTransportError || error is CancellationError { return error }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return AlphaTransportError.timeout
            case .cancelled: return CancellationError()
            case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
                 .networkConnectionLost, .dnsLookupFailed, .internationalRoamingOff,
                 .callIsActive, .dataNotAllowed:
                return AlphaTransportError.network
            default: return AlphaTransportError.network
            }
        }
        return error
    }

    static func mime(from http: HTTPURLResponse) -> String {
        let raw = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
        return String(raw.split(separator: ";").first.map(String.init) ?? raw)
    }

    static func mime(for file: URL) -> String {
        switch file.pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        default: return "application/octet-stream"
        }
    }
}

/// 禁止自动跟随重定向（账号路径下载文件要先校验目标，见 alpha-session.js fetchFor 的 file 分支）。
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private extension String {
    /// 对应 JS `encodeURIComponent` 的查询值转义。
    var escapedForQuery: String {
        addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))) ?? self
    }
}
