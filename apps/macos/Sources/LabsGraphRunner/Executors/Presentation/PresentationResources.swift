import Foundation
import LabsGraphCore

/// 从 PC09 的打包资源读取版式和关键页骨架。
public enum PresentationResources {
  public static func library() throws -> [JSONValue] {
    try JSONValue.parse(Data(contentsOf: RunnerResources.url("design-md/index.json"))).arrayValue ?? []
  }

  public static func layouts() throws -> [JSONValue] {
    try JSONValue.parse(Data(contentsOf: RunnerResources.url("layouts/deck-layouts.json")))["layouts"]?.arrayValue ?? []
  }

  /// 以网页 `pageSkeletons` 的字段与顺序构造输入，保留资源文件中嵌套字段的顺序。
  public static func skeletons() throws -> [String: JSONValue] {
    let raw = try String(contentsOf: RunnerResources.url("layouts/slide-style-skeletons.json"), encoding: .utf8)
    let root = try CompactJSON.object(CompactJSON.compact(raw))
    guard let pages = root["pages"] else { throw PresentationPure.ValidationError("缺少演示页面骨架。") }
    var result: [String: JSONValue] = [:]
    for page in try CompactJSON.array(pages) {
      let fields = try CompactJSON.object(page)
      guard let idRaw = fields["id"], let id = try JSONValue.parse(Data(idRaw.utf8)).stringValue else {
        throw PresentationPure.ValidationError("演示页面骨架无效。")
      }
      let names = ["id", "label", "name", "capacity", "canvas", "slots", "shapes"]
      let parts = try names.map { name -> String in
        guard let value = fields[name] else { throw PresentationPure.ValidationError("演示页面骨架无效。") }
        return "\"\(name)\":\(value)"
      }
      result["skel_\(id)"] = .string("{" + parts.joined(separator: ",") + "}")
    }
    return result
  }
}

/// 资源是静态 JSON，扫描字符串时保留引号内空白，便于保持 JavaScript 的属性顺序。
private enum CompactJSON {
  static func compact(_ s: String) -> String {
    var result = "", quoted = false, escaped = false
    for c in s {
      if quoted {
        result.append(c)
        if escaped { escaped = false }
        else if c == "\\" { escaped = true }
        else if c == "\"" { quoted = false }
      } else if c == "\"" { quoted = true; result.append(c) }
      else if !c.isWhitespace { result.append(c) }
    }
    return result
  }
  static func split(_ input: String, opening: Character, closing: Character) throws -> [String] {
    guard input.first == opening, input.last == closing else { throw PresentationPure.ValidationError("演示资源格式无效。") }
    let content = input.dropFirst().dropLast()
    var result: [String] = [], part = "", depth = 0, quoted = false, escaped = false
    for c in content {
      if quoted {
        part.append(c)
        if escaped { escaped = false }
        else if c == "\\" { escaped = true }
        else if c == "\"" { quoted = false }
      } else if c == "\"" { quoted = true; part.append(c) }
      else if c == "{" || c == "[" { depth += 1; part.append(c) }
      else if c == "}" || c == "]" { depth -= 1; part.append(c) }
      else if c == "," && depth == 0 { result.append(part); part = "" }
      else { part.append(c) }
    }
    if !part.isEmpty { result.append(part) }
    guard !quoted && depth == 0 else { throw PresentationPure.ValidationError("演示资源格式无效。") }
    return result
  }
  static func array(_ input: String) throws -> [String] { try split(input, opening: "[", closing: "]") }
  static func object(_ input: String) throws -> [String: String] {
    var result: [String: String] = [:]
    for field in try split(input, opening: "{", closing: "}") {
      guard let colon = field.firstIndex(of: ":"),
        let key = try JSONValue.parse(Data(field[..<colon].utf8)).stringValue else {
        throw PresentationPure.ValidationError("演示资源格式无效。")
      }
      result[key] = String(field[field.index(after: colon)...])
    }
    return result
  }
}
