import Foundation
import LabsGraphCore

struct PresentationStyleArchive {
  var name: String
  var label: String
  var spec: JSONValue
  var designMd: String
  var pageNotes: String
  var themeCss: String
  var examples: [(String, String)]
  var hero: PresentationImage?

  static func load(history: String, direction: String, root: URL) throws -> PresentationStyleArchive {
    let dir = root.appendingPathComponent(history, isDirectory: true)
    func read(_ file: String) -> Data? { try? Data(contentsOf: dir.appendingPathComponent(file)) }
    guard let meta = read("meta.json") else { throw PresentationPure.ValidationError("找不到上游样式的生成记录，请重新运行 PPT 样式节点。") }
    let parsed = try JSONValue.parse(meta)
    guard let candidate = parsed["candidates"]?.arrayValue?.first(where: { $0["id"]?.stringValue == direction && $0["ok"] == true }),
      let bytes = read("\(direction)-plan.json") else { throw PresentationPure.ValidationError("上游选用的风格不可用，请在样式节点重新选用。") }
    let plan = try JSONValue.parse(bytes)
    let builtin = try? String(contentsOf: RunnerResources.url("design-md/\(direction).md"), encoding: .utf8)
    let design = plan["design_md"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
      ?? read("\(direction)-DESIGN.md").flatMap { String(data: $0, encoding: .utf8) } ?? builtin ?? ""
    let layouts = try PresentationResources.layouts()
    let kinds = layouts.compactMap { $0["example"]?.stringValue }
    func toKind(_ value: String) -> String {
      let escaped = kinds.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
      let pattern = "data-page=([\"']?)(\(escaped))\\1"
      return value.replacingOccurrences(of: pattern, with: "data-kind=\"$2\"", options: .regularExpression)
    }
    var examples: [(String, String)] = []
    for kind in kinds {
      guard let data = read("\(direction)-\(kind).html"), let html = String(data: data, encoding: .utf8),
        let re = try? NSRegularExpression(pattern: "<body>([\\s\\S]*)</body>"),
        let match = re.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) else { continue }
      let body = (html as NSString).substring(with: match.range(at: 1))
        .replacingOccurrences(of: "url\\(\"data:[^\"]+\"\\)", with: "var(--asset-hero)", options: .regularExpression)
      examples.append((kind, toKind(body)))
    }
    var hero: PresentationImage?
    for ext in ["jpg", "png", "webp"] {
      if let bytes = read("\(direction)-hero.\(ext)") {
        hero = PresentationImage(data: bytes, mime: ext == "jpg" ? "image/jpeg" : "image/\(ext)")
        break
      }
    }
    let label = candidate["label"]?.stringValue ?? ""
    return PresentationStyleArchive(name: candidate["spec"]?["name"]?.stringValue ?? (label.isEmpty ? direction : label), label: label, spec: candidate["spec"] ?? .null,
      designMd: design, pageNotes: plan["page_notes"]?.stringValue ?? "", themeCss: toKind(plan["theme_css"]?.stringValue ?? ""), examples: examples, hero: hero)
  }
}
