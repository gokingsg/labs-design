import Foundation

/// 参考源 `server/illustrations.js` 和 `pose-composite.js`，从 PC09 内置素材读取人物引用。
enum PresentationAssets {
  static func image(id: String) throws -> PresentationImage {
    let assets = try RunnerCatalogs.illustrations().assets
    let prefix = "poseboard_v1_"
    if !id.hasPrefix(prefix) {
      guard let item = assets.first(where: { $0["id"] == id }) else {
        throw PresentationPure.ValidationError("人物素材不存在，请重新选择。")
      }
      return PresentationImage(data: try Data(contentsOf: RunnerResources.url("illustrations/" + item["path"])), mime: "image/png")
    }
    let ids = String(id.dropFirst(prefix.count)).components(separatedBy: "~")
    let items = ids.compactMap { id in assets.first(where: { $0["id"] == id }) }
    guard (2...6).contains(ids.count), items.count == ids.count, items.allSatisfy({ $0["kind"] == "pose" }),
      Set(items.map { $0["characterId"] }).count == items.count else {
      throw PresentationPure.ValidationError("合并人物参考无效，请重新准备参考。")
    }
    func escape(_ value: String) -> String {
      value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&apos;")
    }
    let columns = min(3, items.count), rows = (items.count + columns - 1) / columns
    var tiles = ""
    for (index, item) in items.enumerated() {
      let x = (index % columns) * 640, y = (index / columns) * 704
      let data = try Data(contentsOf: RunnerResources.url("illustrations/" + item["path"]))
      tiles += "<image x=\"\(x + 16)\" y=\"\(y + 16)\" width=\"608\" height=\"608\" preserveAspectRatio=\"xMidYMid meet\" href=\"data:image/png;base64,\(data.base64EncodedString())\"/>"
      tiles += "<text x=\"\(x + 320)\" y=\"\(y + 653)\" text-anchor=\"middle\" font-family=\"Arial\" font-size=\"22\" fill=\"#222\">\(escape(item["name"]))</text>"
      tiles += "<text x=\"\(x + 320)\" y=\"\(y + 681)\" text-anchor=\"middle\" font-family=\"Arial\" font-size=\"16\" fill=\"#555\">\(escape(item["action"] + " / " + item["view"]))</text>"
    }
    let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(columns * 640)\" height=\"\(rows * 704)\"><rect width=\"100%\" height=\"100%\" fill=\"white\"/>\(tiles)</svg>"
    return PresentationImage(data: try LocalImages.svgToPNG(Data(svg.utf8)), mime: "image/png")
  }
}
