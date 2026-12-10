import Foundation
import LabsGraphCore

public struct LocalNodeExecutor: NodeExecutor {
  private static let pixelError =
    "无法读取图片像素（跨域限制或图片格式不支持），请下载 PNG/JPEG/WebP 后上传。"
  private static let svgError = "请使用 PNG、JPEG 或 WebP 原图取色，不支持 SVG。"
  /// 网页地址的图片不在本机下载（不经授权访问外部网络）。
  public static let webError = "只能读取本机图片或 Alpha 生成的图片；网页上的图片请先下载，再在参考图节点上传。"
  public static let loginError = "需要登录 Alpha 才能读取上游生成的图片，请到「设置 › 账号」登录后重试。"
  public static let downloadError = "上游生成的图片已无法下载，请重新运行上游节点后再取色。"

  public init() {}

  private func error(_ text: String) -> NodeOutput {
    NodeOutput(status: .error, notes: text, mock: false)
  }

  private func success(_ value: JSONValue, port: String, type: PortType, notes: String)
    -> NodeOutput
  {
    NodeOutput(
      status: .done, ports: [port: value], notes: notes, mock: false, result: value,
      resultType: type)
  }

  private func localReference(_ value: JSONValue) -> JSONValue {
    if let path = value.stringValue {
      if let url = URL(string: path), url.isFileURL {
        return .object(["kind": "local", "path": .string(url.path)])
      }
      if !path.hasPrefix("data:"), !path.contains("://") {
        return .object(["kind": "local", "path": .string(path)])
      }
    }
    return value
  }

  private enum ImageSourceError: Error {
    case invalid, svg, remote
  }

  /// 本地文件或 data URL 直接读；Alpha 文件引用由 alphaImageData 下载，网页地址不下载。
  private func imageData(_ image: JSONValue) throws -> (data: Data, identifier: String) {
    if image["kind"]?.stringValue == "local", let path = image["path"]?.stringValue, !path.isEmpty {
      if path.lowercased().hasSuffix(".svg") {
        throw ImageSourceError.svg
      }
      guard !path.contains("://") else {
        throw ImageSourceError.remote
      }
      do {
        return (try Data(contentsOf: URL(fileURLWithPath: path)), path)
      } catch {
        throw ImageSourceError.invalid
      }
    }
    if let value = image.stringValue, value.lowercased().hasPrefix("data:") {
      guard let comma = value.firstIndex(of: ",") else {
        throw ImageSourceError.invalid
      }
      let header = value[...comma].lowercased()
      if header.hasPrefix("data:image/svg") {
        throw ImageSourceError.svg
      }
      guard
        ["data:image/png;base64,", "data:image/jpeg;base64,", "data:image/webp;base64,"].contains(
          header),
        let data = Data(base64Encoded: String(value[value.index(after: comma)...]))
      else {
        throw ImageSourceError.invalid
      }
      return (data, value)
    }
    throw ImageSourceError.remote
  }

  /// Alpha 生成的图（平台文件 / 历史存档引用）：先读本地存档，没有再用已登录账号下载（用户决定 2026-12-10）。
  private func alphaImageData(_ image: JSONValue, context: RunContext) async throws -> (data: Data, identifier: String) {
    guard let object = image.objectValue,
          object["fileId"] != nil || object["historyId"] != nil || object["assetId"] != nil else {
      throw RunnerError(Self.webError)
    }
    let identifier = [object["fileId"], object["historyId"], object["file"], object["assetId"]]
      .compactMap { $0?.stringValue }.filter { !$0.isEmpty }.joined(separator: "/")
    do {
      return (try await ImageSupport.imageData(image, context: context).data, "alpha:" + identifier)
    } catch let failure as RunnerError {
      if failure.message.contains("尚未配置")
        || RoleCredentials.resolve(role: "generate", project: context.projectId, store: context.credentials) == nil
          && RoleCredentials.resolve(role: "refine", project: context.projectId, store: context.credentials) == nil {
        throw RunnerError(Self.loginError)
      }
      throw RunnerError(Self.downloadError)
    }
  }

  private func runPalette(image: JSONValue, context: RunContext) async throws -> NodeOutput {
    let source: (data: Data, identifier: String)
    do {
      source = try imageData(image)
    } catch ImageSourceError.svg {
      return error(Self.svgError)
    } catch ImageSourceError.remote {
      do {
        source = try await alphaImageData(image, context: context)
      } catch let failure as RunnerError {
        return error(failure.message)
      }
    } catch {
      return self.error(Self.pixelError)
    }
    if let prefix = String(data: source.data.prefix(4096), encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      prefix.hasPrefix("<svg") || (prefix.hasPrefix("<?xml") && prefix.contains("<svg"))
    {
      return error(Self.svgError)
    }
    let pixels: RGBAPixels
    do {
      pixels = try LocalImages.decode(source.data, maxDimension: 256)
    } catch {
      return self.error(Self.pixelError)
    }
    do {
      let colors = try LocalPalette.extract(pixels.rgba)
      let colorValue = try JSONValue.parse(JSONEncoder().encode(colors))
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      let value: JSONValue = .object([
        "colors": colorValue,
        "signature": .string(
          PaletteReferenceKey.make(imageURL: source.identifier, project: context.projectId)),
        "projectId": .string(context.projectId),
        "method": "local",
        "real": true,
        "module": "design.palette",
        "at": .string(formatter.string(from: Date())),
      ])
      // 参考 Weavy：色板以纯色堆叠图和色号文字输出，可接到任何图片或文字输入（负责人决定 2026-12-10）。
      var ports: [String: JSONValue] = ["text": .string(LocalPalette.text(colors))]
      if let png = LocalImages.palettePNG(colors.map(\.hex)) {
        ports["image"] = .string("data:image/png;base64," + png.base64EncodedString())
      }
      return NodeOutput(
        status: .done, ports: ports, notes: "本地五色提取；角色为建议，可手动调整。", mock: false,
        result: value, resultType: .palette)
    } catch let failure as PaletteError {
      return error(failure.errorDescription ?? "色板提取失败。")
    } catch {
      return self.error("色板提取失败。")
    }
  }

  public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws
    -> NodeOutput
  {
    let params = node.data.params
    switch node.data.defId {
    case "io.brief":
      guard let value = params["value"], value != .null, value != .string("") else {
        return error("输入节点未填写内容。")
      }
      return success(value, port: "text", type: .text, notes: "用户提供的输入。")
    case "io.image":
      if let upstream = inputs["image"]?.first {
        return success(upstream.value, port: "image", type: .image, notes: "继承上游参考图。")
      }
      var value = params["value"]
      if let images = params["images"]?.arrayValue, !images.isEmpty {
        value = .array(images.map(localReference))
      }
      if let value, value != .null, value != .string(""), value != .array([]) {
        return success(localReference(value), port: "image", type: .image, notes: "用户提供的输入。")
      }
      return error("输入节点未填写内容。")
    case "io.output":
      guard let input = inputs["result"]?.first else {
        return error("输出节点没有连入任何结果。")
      }
      return NodeOutput(
        status: .done,
        notes: "最终结果(来源:\(input.sourceNode))。",
        mock: false,
        result: input.value,
        resultType: .any
      )
    case "design.palette":
      guard let input = inputs["image"]?.first else {
        return error("请选择图片，或先运行上游节点。")
      }
      return try await runPalette(image: input.value.arrayValue?.first ?? input.value, context: context)
    default:
      return error("未知本地节点类型：\(node.data.defId)。")
    }
  }
}
