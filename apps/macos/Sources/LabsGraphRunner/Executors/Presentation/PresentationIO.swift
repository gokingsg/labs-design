import Foundation
import LabsAlpha
import LabsGraphCore

struct PresentationImage {
  var data: Data
  var mime: String
  var ext: String { mime == "image/jpeg" ? "jpg" : mime == "image/webp" ? "webp" : "png" }
  var dataURL: String { "data:\(mime);base64,\(data.base64EncodedString())" }
}

enum PresentationIO {
  static func validCredential(_ value: (workflowId: String, credential: AlphaCredential)?) -> Bool {
    guard let value, !value.workflowId.isEmpty else { return false }
    switch value.credential {
    case .token(let token): return !token.isEmpty
    case .account(let session): return !session.isEmpty
    }
  }
  static func brief(_ node: GraphNode, inputs: [String: [PortInput]]) throws -> JSONValue {
    guard let upstream = inputs["brief"]?.first else { return node.data.params["brief"] ?? "" }
    guard let text = upstream.value.stringValue, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw PresentationPure.ValidationError("已连接的文本内容尚不可用。")
    }
    return .string(text)
  }
  static func inputValues(_ inputs: [String: [PortInput]], _ key: String) -> [JSONValue] {
    (inputs[key] ?? []).flatMap { $0.value.arrayValue ?? [$0.value] }
  }
  static func image(_ reference: JSONValue, index: Int = 0, context: RunContext, credential: AlphaCredential) async throws -> PresentationImage {
    if let id = reference["assetId"]?.stringValue ?? reference["source"]?["assetId"]?.stringValue {
      return try PresentationAssets.image(id: id)
    }
    let source = reference["source"]?.objectValue == nil ? reference : (reference["source"] ?? reference)
    var bytes: Data
    var mime: String?
    if let text = source.stringValue, text.hasPrefix("data:") {
      let re = try NSRegularExpression(pattern: "^data:([^;,]+)?(;base64)?,(.*)$", options: .dotMatchesLineSeparators)
      guard let match = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
        throw PresentationPure.ValidationError("第 \(index + 1) 张图片不是有效的 data URL")
      }
      let raw = text as NSString
      mime = match.range(at: 1).location == NSNotFound ? "image/png" : raw.substring(with: match.range(at: 1))
      let encoded = raw.substring(with: match.range(at: 3))
      if match.range(at: 2).location != NSNotFound {
        let clean = encoded.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "-" || $0 == "_" || $0 == "=") }
          .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = clean + String(repeating: "=", count: (4 - clean.count % 4) % 4)
        bytes = Data(base64Encoded: padded, options: .ignoreUnknownCharacters) ?? Data()
      } else {
        guard let decoded = encoded.removingPercentEncoding else { throw PresentationPure.ValidationError("第 \(index + 1) 张图片不是有效的 data URL") }
        bytes = Data(decoded.utf8)
      }
    } else if source["kind"]?.stringValue == "local", let path = source["path"]?.stringValue, !path.contains("://") {
      bytes = try Data(contentsOf: URL(fileURLWithPath: path))
    } else if source["kind"]?.stringValue == "file" || source["fileId"] != nil || source["historyId"] != nil {
      let history = source["historyId"]?.stringValue ?? "", file = source["file"]?.stringValue ?? ""
      let validHistory = history.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
      let validFile = file.range(of: "^[A-Za-z0-9][A-Za-z0-9_.-]*$", options: .regularExpression) != nil
      let root = context.historyDirectory.resolvingSymlinksInPath().standardizedFileURL.path
      let local = context.historyDirectory.appendingPathComponent(history).appendingPathComponent(file).resolvingSymlinksInPath().standardizedFileURL
      if validHistory && validFile && local.path.hasPrefix(root + "/"), let data = try? Data(contentsOf: local) {
        bytes = data
        switch local.pathExtension.lowercased() {
        case "png": mime = "image/png"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "webp": mime = "image/webp"
        default: mime = "application/octet-stream"
        }
      } else {
        guard let id = source["fileId"]?.stringValue, id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
          throw PresentationPure.ValidationError("底图缺少有效的文件引用，请重新生成或上传底图。")
        }
        let workflow = source["workflowId"]?.stringValue
        var owner = credential
        if let workflow, !workflow.isEmpty {
          let roles = ["slideStyle", "deck", "slideStyleAuto", "vectorize", "separation", "rationale", "fusion", "creative", "style", "illustration", "generate", "refine"]
          let projects = Array(NSOrderedSet(array: [context.projectId, "4076", "4336"])) as? [String] ?? [context.projectId]
          let found = projects.lazy.flatMap { project in roles.lazy.compactMap { context.credentials.credential(role: $0, project: project) } }.first { $0.workflowId == workflow }
          guard let found else { throw PresentationPure.ValidationError("素材所属工作流尚未配置，请重新上传图片。") }
          owner = found.credential
        }
        do { (bytes, mime) = try await context.alpha.download(fileId: id, workflowId: workflow, credential: owner) }
        catch {
          if error is CancellationError { throw error }
          throw PresentationPure.ValidationError("底图的平台文件已不可用，且未找到本地存档，请重新生成或上传底图。")
        }
      }
    } else if source.stringValue != nil {
      throw PresentationPure.ValidationError("第 \(index + 1) 张图片不是有效的 data URL")
    } else { throw PresentationPure.ValidationError("无法读取参考图。") }
    if mime == nil {
      if bytes.starts(with: [0x89, 0x50, 0x4e, 0x47]) { mime = "image/png" }
      else if bytes.starts(with: [0xff, 0xd8, 0xff]) { mime = "image/jpeg" }
      else if bytes.count >= 12, String(data: bytes.prefix(4), encoding: .ascii) == "RIFF", String(data: bytes[8..<12], encoding: .ascii) == "WEBP" { mime = "image/webp" }
    }
    return PresentationImage(data: bytes, mime: mime ?? "application/octet-stream")
  }
  static func upload(_ image: PresentationImage, name: String, workflow: String, credential: AlphaCredential, context: RunContext) async throws -> String {
    let dir = context.historyDirectory.appendingPathComponent(".presentation-upload-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent(name)
    try image.data.write(to: file)
    return try await context.alpha.upload(workflowId: workflow, file: file, credential: credential)
  }
  static func download(_ id: String, workflow: String, credential: AlphaCredential, context: RunContext) async throws -> PresentationImage {
    for attempt in 0...1 {
      do {
        let (data, mime) = try await context.alpha.download(fileId: id, workflowId: workflow, credential: credential)
        return optimize(PresentationImage(data: data, mime: mime))
      } catch {
        if attempt == 1 || error is CancellationError { throw error }
        try await Task.sleep(nanoseconds: 1_500_000_000)
      }
    }
    throw PresentationPure.ValidationError("生成素材下载失败。")
  }
  static func optimize(_ image: PresentationImage) -> PresentationImage {
    let jpeg = LocalImages.jpegOrOriginal(image.data)
    return jpeg.count < image.data.count ? PresentationImage(data: jpeg, mime: "image/jpeg") : image
  }
  static func checkBody(_ input: [String: JSONValue], limit: Int = 60 * 1024 * 1024) throws {
    if try json(.object(input)).count > limit { throw PresentationPure.ValidationError("请求体过大") }
  }
  static func json(_ value: JSONValue, pretty: Bool = false) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.withoutEscapingSlashes]
    return try encoder.encode(value)
  }
  static func jsonString(_ value: JSONValue) throws -> String { String(decoding: try json(value), as: UTF8.self) }
  static func orderedObject(_ pairs: [(String, JSONValue)]) throws -> String {
    try "{" + pairs.map { try jsonString(.string($0.0)) + ":" + jsonString($0.1) }.joined(separator: ",") + "}"
  }
  static func paletteString(_ value: JSONValue) throws -> String {
    let colors = value["colors"]?.arrayValue ?? []
    let encoded = try colors.map { color -> String in
      var pairs: [(String, JSONValue)] = [("hex", color["hex"] ?? .null)]
      if let role = color["role"] { pairs.append(("role", role)) }
      return try orderedObject(pairs)
    }
    return "{\"colors\":[" + encoded.joined(separator: ",") + "]}"
  }
  static func write(_ value: JSONValue, to url: URL) throws { try json(value, pretty: true).write(to: url) }
  static func html(_ string: String) -> String {
    string.replacingOccurrences(of: "^\\s*```[a-z]*\\s*", with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: "```\\s*$", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func errorMessage(_ error: Error) -> String {
    if let error = error as? AlphaTransportError { return error.description }
    if let error = error as? AlphaError { return error.description }
    return error.localizedDescription
  }
  static func now() -> String {
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: Date())
  }
}
