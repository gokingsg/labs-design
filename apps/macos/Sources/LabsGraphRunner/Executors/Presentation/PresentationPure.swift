import Foundation
import LabsGraphCore

/// 与 node-canvas/shared/slide-style.js 及 server/slide-style.js 对照的纯函数。
public enum PresentationPure {
  public struct ValidationError: Error, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
  }

  private static func palette(_ value: JSONValue?) throws -> JSONValue {
    guard let value, value != .null, value != .bool(false) else { return .null }
    guard let colors = value["colors"]?.arrayValue, !colors.isEmpty else {
      throw ValidationError("色板格式无效，请重新生成色板。")
    }
    var out: [JSONValue] = []
    for color in colors {
      guard let hex = color["hex"]?.stringValue,
        matches("^#[0-9a-f]{6}$", hex, options: .caseInsensitive).count == 1 else {
        throw ValidationError("色板格式无效，请重新生成色板。")
      }
      var fields: [String: JSONValue] = ["hex": .string(hex)]
      if let role = color["role"] { fields["role"] = role }
      out.append(.object(fields))
    }
    return .object(["colors": .array(out)])
  }

  public static func validateSlideStyle(_ input: [String: JSONValue]) throws -> JSONValue {
    let brief = (input["brief"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if brief.utf16.count > 4000 { throw ValidationError("风格描述最多 4000 字。") }
    guard let refs = input["refs"]?.arrayValue, refs.count <= 4 else {
      throw ValidationError("参考图最多 4 张。")
    }
    if brief.isEmpty && refs.isEmpty { throw ValidationError("请至少提供一张参考图或一段风格描述。") }
    return .object(["brief": .string(brief), "refs": .array(refs), "palette": try palette(input["palette"])])
  }

  public static func validateDeck(_ input: [String: JSONValue]) throws -> JSONValue {
    let brief = (input["brief"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if brief.isEmpty || brief.utf16.count > 30000 { throw ValidationError("请填写整套演示内容（最多 30000 字）。") }
    let count: Double?
    switch input["pageCount"] {
    case .number(let n): count = n
    case .string(let s): count = s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : Double(s)
    case .bool(let b): count = b ? 1 : 0
    case .null: count = 0
    default: count = nil
    }
    guard let count, count.isFinite, count.rounded(.towardZero) == count, (2...30).contains(count) else {
      throw ValidationError("整套幻灯片页数须为 2–30。")
    }
    guard let style = input["style"], let history = style["historyId"]?.stringValue,
      let direction = style["direction"]?.stringValue,
      !matches("^slidestyle-[A-Za-z0-9_-]+$", history).isEmpty,
      !matches("^[A-Za-z0-9_-]+(?:\\.[A-Za-z0-9_-]+)*$", direction).isEmpty else {
      throw ValidationError("请连接 PPT 样式节点并选用一个风格。")
    }
    guard let attachments = input["attachments"]?.arrayValue, attachments.count <= 6 else {
      throw ValidationError("图片附件最多 6 张。")
    }
    return .object(["brief": .string(brief), "pageCount": .number(count),
      "style": .object(["historyId": .string(history), "direction": .string(direction)]),
      "logo": input["logo"] ?? .null, "attachments": .array(attachments), "palette": try palette(input["palette"])])
  }
  private static func matches(_ pattern: String, _ text: String, options: NSRegularExpression.Options = []) -> [(NSTextCheckingResult, NSString)] {
    let source = text as NSString
    guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
    return re.matches(in: text, range: NSRange(location: 0, length: source.length)).map { ($0, source) }
  }

  public static func pickStyles<T>(_ library: [T], count: Int = 3, random: () -> Double) -> [T] {
    var pool = library
    var result: [T] = []
    while result.count < count && !pool.isEmpty {
      let index = Int(floor(random() * Double(pool.count)))
      guard pool.indices.contains(index) else { break }
      result.append(pool.remove(at: index))
    }
    return result
  }

  public static func specFromFields(_ fields: [String: JSONValue]) -> JSONValue {
    func text(_ key: String) -> String { fields[key]?.stringValue ?? "" }
    let roles = ["background", "surface", "primary", "secondary", "accent", "text", "muted"]
    let palette: [JSONValue] = text("palette").components(separatedBy: "\n").compactMap { line in
      guard let (match, source) = matches("#[0-9a-f]{6}\\b", line, options: .caseInsensitive).first else { return nil }
      let hex = source.substring(with: match.range)
      let tail = source.substring(from: match.range.location + match.range.length).trimmingCharacters(in: .whitespacesAndNewlines)
      let role = roles.first { tail.lowercased().hasPrefix($0) } ?? "accent"
      // JavaScript slice(role.length) also applies when the fallback role was not present.
      let rest = String(tail.dropFirst(role.count))
      let usage = rest.replacingOccurrences(of: "^[\\s:：,，-]+", with: "", options: .regularExpression)
      return .object(["hex": .string(hex.uppercased()), "role": .string(role), "usage": .string(usage)])
    }
    func first(_ text: String) -> String {
      let part = (text.components(separatedBy: ",").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      return part.replacingOccurrences(of: "^[\"']|[\"']$", with: "", options: .regularExpression)
    }
    let keywords = text("keywords").components(separatedBy: CharacterSet(charactersIn: "，,、"))
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map(JSONValue.string)
    return .object([
      "name": .string(text("name").isEmpty ? "未命名风格" : text("name")),
      "mood": .object(["keywords": .array(keywords), "summary": .string(text("philosophy"))]),
      "palette": .array(palette),
      "typography": .object([
        "heading": .object(["family": .string(first(text("heading_font"))), "fallback": .string(text("heading_font")), "note": .string(text("font_note"))]),
        "body": .object(["family": .string(first(text("body_font"))), "fallback": .string(text("body_font"))])
      ])
    ])
  }

  public static func pageAssetKeys(themeCss: String, html: String, pageId: String, keys: [String]) -> [String] {
    var used = Set(keys.filter { html.contains("--asset-" + $0) })
    for (match, source) in matches("([^{}]*)\\{([^{}]*)\\}", themeCss) {
      let selector = source.substring(with: match.range(at: 1))
      let body = source.substring(with: match.range(at: 2))
      let pages = matches("data-page=[\"']?([\\w-]+)", selector).map { $0.1.substring(with: $0.0.range(at: 1)) }
      if !pages.isEmpty && !pages.contains(pageId) { continue }
      for key in keys where body.contains("--asset-" + key) { used.insert(key) }
    }
    return keys.filter { used.contains($0) }
  }

  /// 按调用者提供的顺序写入素材变量，保持与 JS Object.entries 一致。
  public static func pageDocument(themeCss: String, html: String, title: String, assets: [(String, String)] = [], pageId: String = "") -> String {
    let keys = pageAssetKeys(themeCss: themeCss, html: html, pageId: pageId, keys: assets.map(\.0))
    var css = themeCss, body = html
    var variables: [String] = []
    for (key, value) in assets where keys.contains(key) {
      let url = "url(\"\(value)\")"
      if url.utf16.count < 1_900_000 { variables.append("--asset-\(key):\(url)") }
      else {
        let pattern = "var\\(\\s*--asset-" + NSRegularExpression.escapedPattern(for: key) + "\\s*\\)"
        if let re = try? NSRegularExpression(pattern: pattern) {
          let replacement = NSRegularExpression.escapedTemplate(for: url)
          css = re.stringByReplacingMatches(in: css, range: NSRange(location: 0, length: (css as NSString).length), withTemplate: replacement)
          body = re.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: (body as NSString).length), withTemplate: replacement)
        }
      }
    }
    let root = variables.isEmpty ? "" : ":root{\(variables.joined(separator: ";"))}"
    let cleanTitle = title.replacingOccurrences(of: "[<&\"]", with: "", options: .regularExpression)
    let csp = "default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:"
    return "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"\(csp)\"><meta name=\"viewport\" content=\"width=960\"><title>\(cleanTitle)</title><style>html,body{margin:0;padding:0}body{width:960px;height:540px;overflow:hidden}.slide{position:relative;width:960px;height:540px;overflow:hidden;box-sizing:border-box}\(root)\(css)</style></head><body>\(body)</body></html>"
  }
}
