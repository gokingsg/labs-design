import Foundation
import LabsAlpha
import LabsGraphCore

/// 收集 server/index.js 的 alphaStreamRun 与 collectNodeOutput 中间结果。
public struct PresentationStreamResult {
  public var terminal: AlphaRunResult
  public var nodes: [String: JSONValue]
  public var timing: [String: Double]
}

public enum PresentationStream {
  public static func collect(_ stream: AsyncThrowingStream<AlphaStreamEvent, Error>) async throws -> PresentationStreamResult {
    var nodes: [String: JSONValue] = [:]
    var timing: [String: Double] = [:]
    var requestID: String?
    var isMock = false
    for try await event in stream {
      requestID = requestID ?? event.data["request_id"]?.stringValue
      isMock = isMock || event.mock
      if event.name == "node.debug", let id = event.data["id"]?.stringValue {
        var node = nodes[id]?.objectValue ?? [:]
        walk(event.data["groups"] ?? .null, into: &node)
        nodes[id] = .object(node)
      }
      if event.name == "node.completed", let id = event.data["id"]?.stringValue,
        (event.data["caller_chain"]?.arrayValue?.count ?? 0) <= 1,
        let duration = event.data["duration_ms"]?.doubleValue, duration.isFinite {
        timing[id] = (duration / 100).rounded() / 10
      }
      if var terminal = event.terminalResult(requestId: requestID) {
        terminal.mock = isMock
        return PresentationStreamResult(terminal: terminal, nodes: nodes, timing: timing)
      }
    }
    throw AlphaError.aborted("平台连接提前结束，未收到完成事件。")
  }

  private static func walk(_ value: JSONValue, into node: inout [String: JSONValue]) {
    if let children = value.arrayValue {
      for child in children { walk(child, into: &node) }
      return
    }
    guard let object = value.objectValue else { return }
    let id = object["id"]?.stringValue ?? ""
    if id.hasPrefix("llm:output:") || id.hasPrefix("agent:output:") {
      if let text = object["children"]?.arrayValue?.first(where: { $0["type"]?.stringValue == "text" })?["title"]?.stringValue {
        node["text"] = .string(text)
        if let data = text.data(using: .utf8), let parsed = try? JSONValue.parse(data), parsed.objectValue != nil || parsed.arrayValue != nil {
          node["fields"] = parsed
        }
      }
    }
    if object["title"]?.stringValue == "Output Files",
      let items = object["children"]?.arrayValue?.first?["items"]?.arrayValue {
      for item in items {
        guard let name = item["data"]?["file_name"]?.stringValue, let data = name.data(using: .utf8),
          let parsed = try? JSONValue.parse(data), parsed["id"] != nil else { continue }
        var files = node["files"]?.arrayValue ?? []
        files.append(parsed)
        node["files"] = .array(files)
      }
    }
    for child in object.values { walk(child, into: &node) }
  }
}
