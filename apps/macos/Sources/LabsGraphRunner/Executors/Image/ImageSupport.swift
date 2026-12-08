import Foundation
import LabsAlpha
import LabsGraphCore

/// 图像类执行器共享基础件：图像引用解析、上传下载、data URL 与 MIME 工具。
/// 逐函数对应 `server/index.js` 的 `dataUrlToBlob` / `sourceBytes` / `uploadImage` / `mimeExt` / `mimeForPath`。

/// 一份待上传/已下载的图像字节（对应源的 `{buf, mime, name}`）。
public struct ImageBytes: Sendable {
    public var data: Data
    public var mime: String
    public var name: String
    public init(data: Data, mime: String, name: String) {
        self.data = data; self.mime = mime; self.name = name
    }
}

extension CancellationToken {
    /// 协作式取消：执行器在等待网络或循环处检查。
    public func throwIfCancelled() throws {
        if isCancelled { throw RunnerError("运行已取消。") }
    }
}

public enum ImageSupport {
    /// PC05a 的九个图像类执行器（角色名 → 执行器）；演示文稿角色由 PC05b 注册。
    public static func imageExecutors() -> [String: NodeExecutor] {
        [
            "generate": GenerateExecutor(),
            "refine": RefineExecutor(),
            "creative": CreativeExecutor(),
            "style": StyleExecutor(),
            "illustration": IllustrationExecutor(),
            "rationale": RationaleExecutor(),
            "fusion": FusionExecutor(),
            "separation": SeparationExecutor(),
            "vectorize": VectorizeExecutor(),
        ]
    }


    // MARK: dataUrlToBlob（server/index.js）

    public static func dataURLToBlob(_ value: String, _ index: Int) throws -> ImageBytes {
        guard value.hasPrefix("data:"), let comma = value.firstIndex(of: ",") else {
            throw RunnerError("第 \(index + 1) 张图片不是有效的 data URL")
        }
        let header = String(value.dropFirst(5).prefix(upTo: comma))
        let mimePart = header.split(separator: ";").first.map(String.init) ?? ""
        let mime = mimePart.isEmpty ? "image/png" : mimePart
        let body = String(value[value.index(after: comma)...])
        let data: Data?
        if header.contains(";base64") {
            data = Data(base64Encoded: body)
        } else {
            data = body.removingPercentEncoding?.data(using: .utf8)
        }
        guard let data else { throw RunnerError("第 \(index + 1) 张图片不是有效的 data URL") }
        let ext = (mime.split(separator: "/").dropFirst().first.map(String.init) ?? "png")
            .replacingOccurrences(of: "jpeg", with: "jpg")
        return ImageBytes(data: data, mime: mime, name: "ref-\(index + 1).\(ext)")
    }

    // MARK: mimeExt / mimeForPath（server/index.js）

    public static func mimeExt(_ mime: String?) -> String {
        let part = (mime ?? "image/png").split(separator: "/").dropFirst().first.map(String.init) ?? "png"
        let cleaned = part.replacingOccurrences(of: "jpeg", with: "jpg")
            .unicodeScalars.filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
        return "." + String(String.UnicodeScalarView(cleaned))
    }

    public static func mimeForPath(_ path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        return [".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp"][ext]
            ?? "application/octet-stream"
    }

    // MARK: 图像引用 → 字节（server/index.js `sourceBytes` / 各服务的 readImage）

    /// 解析调度器流入的图像引用：data URL、本地文件（`{kind:"local"}`）、素材库（assetId）、
    /// 历史存档（historyId+file）、平台文件（fileId，按源顺序在本地存档之后）。
    public static func imageData(_ value: JSONValue, context: RunContext) async throws -> ImageBytes {
        if let text = value.stringValue {
            if text.hasPrefix("data:") { return try dataURLToBlob(text, 0) }
            if !text.contains("://"), !text.isEmpty {
                return try localImageData(path: text)
            }
            // 与源 dataUrlToBlob 对非 data URL 字符串的报错一致。
            throw RunnerError("第 1 张图片不是有效的 data URL")
        }
        guard let object = value.objectValue else {
            throw RunnerError("底图缺少有效的文件引用，请重新生成或上传底图。")
        }
        if object["kind"]?.stringValue == "local", let path = object["path"]?.stringValue, !path.isEmpty {
            return try localImageData(path: path)
        }
        if let assetId = object["assetId"]?.stringValue, !assetId.isEmpty {
            return try AssetLibraries.illustrationBytes(assetId)
        }
        let historyId = object["historyId"]?.stringValue ?? ""
        let file = object["file"]?.stringValue ?? ""
        if !historyId.isEmpty, !file.isEmpty,
           let located = HistoryArchive.locate(historyId: historyId, file: file, in: context.historyDirectory) {
            return ImageBytes(data: try Data(contentsOf: located), mime: mimeForPath(located.path), name: file)
        }
        let fileId = object["fileId"]?.stringValue ?? ""
        if !fileId.isEmpty {
            return try await platformImageData(fileId: fileId, workflowId: object["workflowId"]?.stringValue, context: context)
        }
        throw RunnerError("底图缺少有效的文件引用，请重新生成或上传底图。")
    }

    static func localImageData(path: String) throws -> ImageBytes {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else {
            throw RunnerError("底图缺少有效的文件引用，请重新生成或上传底图。")
        }
        return ImageBytes(data: data, mime: mimeForPath(path), name: url.lastPathComponent)
    }

    /// server/index.js `sourceBytes` 的平台文件分支：按引用里的 workflowId 找凭证，
    /// 找不到时报「素材所属工作流尚未配置，请重新上传图片。」；没有 workflowId 时按 generate/refine 顺序尝试。
    public static func platformImageData(fileId: String, workflowId: String?, context: RunContext) async throws -> ImageBytes {
        guard fileId.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw RunnerError("底图缺少有效的文件引用，请重新生成或上传底图。")
        }
        var chain: [(workflowId: String?, credential: AlphaCredential)] = []
        if let workflowId, !workflowId.isEmpty {
            guard let hit = RoleCredentials.credentialForWorkflow(workflowId, project: context.projectId, store: context.credentials) else {
                throw RunnerError("素材所属工作流尚未配置，请重新上传图片。")
            }
            chain = [(hit.workflowId, hit.credential)]
        } else {
            for role in ["generate", "refine"] {
                if let resolved = RoleCredentials.resolve(role: role, project: context.projectId, store: context.credentials),
                   !chain.contains(where: { $0.credential == resolved.credential }) {
                    chain.append((resolved.workflowId, resolved.credential))
                }
            }
        }
        for entry in chain {
            // PC04 交接：下载平台文件时从引用里取 workflowId 传给 download；账号路径缺失时
            // 传输层会报「当前 Alpha 账号没有此工作流的访问权限。」。
            if let (data, mime) = try? await context.alpha.download(fileId: fileId, workflowId: entry.workflowId ?? workflowId,
                                                                    credential: entry.credential) {
                return ImageBytes(data: data, mime: mime, name: "source.png")
            }
        }
        throw RunnerError("底图的平台文件已不可用，且未找到本地存档，请重新生成或上传底图。")
    }

    // MARK: 上传（server/index.js `uploadImage`）

    /// 写临时文件后走 `AlphaTransport.upload`；失败文案（HTTP 状态）由传输层（PC04）照搬源。
    public static func upload(_ image: ImageBytes, credential: ResolvedRole, context: RunContext) async throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LabsGraphRunner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(image.name)
        try image.data.write(to: file)
        return try await context.alpha.upload(workflowId: credential.workflowId, file: file, credential: credential.credential)
    }

    // MARK: 通用

    /// 执行器取角色的凭证；取不到时抛源文案（不得伪造结果）。
    public static func requireCredential(role: String, message: String, context: RunContext) throws -> ResolvedRole {
        guard let resolved = RoleCredentials.resolve(role: role, project: context.projectId, store: context.credentials) else {
            throw RunnerError(message)
        }
        return resolved
    }

    /// 调用平台工作流并按服务文案包装错误（server 各服务 `call` 的 if(!response.ok)/status!==succeeded 两档）。
    /// - requestPrefix：传输层抛错时的前缀（如「图像融合请求失败：」）。
    /// - statusPrefix：运行返回非成功时的前缀（如「图像融合失败：」）；不传则与 requestPrefix 相同。
    /// - statusFallback：非成功且没有错误消息时的文案。
    public static func runCall(workflowId: String, input: [String: JSONValue], credential: ResolvedRole,
                               context: RunContext, requestPrefix: String, statusPrefix: String? = nil,
                               statusFallback: String) async throws -> AlphaRunResult {
        let result: AlphaRunResult
        do {
            result = try await context.alpha.run(workflowId: workflowId, input: input, credential: credential.credential)
        } catch {
            throw RunnerError(requestPrefix + runnerMessage(error))
        }
        if result.status != .succeeded {
            let message = result.errorMessage ?? result.status.rawValue
            throw RunnerError((statusPrefix ?? requestPrefix) + (message.isEmpty ? statusFallback : message))
        }
        return result
    }

    /// JS `Number(x) || fallback` 与整数夹取（executeGenerate 的 count）。
    public static func clampedCount(_ value: JSONValue?) -> Int {
        let number: Double
        switch value {
        case .number(let n): number = n
        case .string(let s): number = Double(s) ?? .nan
        default: number = .nan
        }
        if number.isNaN || number == 0 { return 3 }
        return min(3, max(1, Int(number)))
    }
}
