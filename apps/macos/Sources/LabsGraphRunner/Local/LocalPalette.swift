import Foundation

public struct PaletteColor: Codable, Equatable {
  public var hex: String
  public var role: String
  public var weight: Double
  public var synthetic: Bool?
  public init(hex: String, role: String, weight: Double, synthetic: Bool? = nil) {
    self.hex = hex
    self.role = role
    self.weight = weight
    self.synthetic = synthetic
  }
}
public enum PaletteError: Error, LocalizedError {
  case invalidPixels, invalidLimit, invisible, invalidCount, invalidRole, invalidWeight, invalidHex
  public var errorDescription: String? {
    switch self {
    case .invalidPixels:
      return "图片像素数据无效。"
    case .invalidLimit:
      return "采样上限无效。"
    case .invisible:
      return "图片没有可提取的可见颜色（可能完全透明）。"
    case .invalidCount:
      return "色板必须恰好包含五种颜色。"
    case .invalidRole:
      return "颜色角色必须是主色或辅助色。"
    case .invalidWeight:
      return "颜色占比无效。"
    case .invalidHex:
      return "颜色必须是 #RRGGBB 格式。"
    }
  }
}
/// 移植 shared/palette.js；输入为非预乘 RGBA8。
public enum LocalPalette {
  private struct Bin {
    var sum: [Double]
    var count: Int
    let key: Int
  }
  private struct Point {
    var rgb: [Double]
    var count: Int
  }
  private static func distance(_ a: [Double], _ b: [Double]) -> Double {
    zip(a, b).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
  }
  private static func hex(_ rgb: [Double]) -> String {
    "#" + rgb.map { String(format: "%02X", Int(max(0, min(255, floor($0 + 0.5))))) }.joined()
  }
  public static func normalize(_ colors: [PaletteColor]) throws -> [PaletteColor] {
    guard colors.count == 5 else {
      throw PaletteError.invalidCount
    }
    return try colors.map { c in
      guard ["primary", "secondary"].contains(c.role) else {
        throw PaletteError.invalidRole
      }
      guard c.weight.isFinite, (0...1).contains(c.weight) else {
        throw PaletteError.invalidWeight
      }
      guard c.hex.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else {
        throw PaletteError.invalidHex
      }
      return PaletteColor(
        hex: c.hex.uppercased(), role: c.role, weight: c.weight,
        synthetic: c.synthetic == true ? true : nil)
    }
  }
  public static func extract(_ rgba: [UInt8], maxSamples: Int = 50000) throws -> [PaletteColor] {
    guard !rgba.isEmpty, rgba.count % 4 == 0 else {
      throw PaletteError.invalidPixels
    }
    guard maxSamples >= 5 else {
      throw PaletteError.invalidLimit
    }
    let stride = max(1, Int(ceil(Double(rgba.count / 4) / Double(maxSamples))))
    var bins: [Int: Bin] = [:]
    for i in Swift.stride(from: 0, to: rgba.count, by: 4 * stride) {
      if rgba[i + 3] < 128 {
        continue
      }
      let key = (Int(rgba[i]) >> 3) * 1024 + (Int(rgba[i + 1]) >> 3) * 32 + (Int(rgba[i + 2]) >> 3)
      var b = bins[key] ?? Bin(sum: [0, 0, 0], count: 0, key: key)
      b.count += 1
      for j in 0..<3 {
        b.sum[j] += Double(rgba[i + j])
      }
      bins[key] = b
    }
    let points = bins.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.key < $1.key }
      .map { bin in Point(rgb: bin.sum.map { $0 / Double(bin.count) }, count: bin.count) }
    guard let first = points.first else {
      throw PaletteError.invisible
    }
    var centers = [first.rgb]
    while centers.count < min(5, points.count) {
      var best: [Double]?
      var score = -1.0
      for p in points {
        let s = centers.map { distance(p.rgb, $0) }.min()! * sqrt(Double(p.count))
        if s > score {
          score = s
          best = p.rgb
        }
      }
      if score <= 0 {
        break
      }
      centers.append(best!)
    }
    var counts: [Int] = []
    for _ in 0..<16 {
      var sums = centers.map { _ in [0.0, 0.0, 0.0] }
      counts = centers.map { _ in 0 }
      for p in points {
        var index = 0
        var best = Double.infinity
        for (j, c) in centers.enumerated() {
          let d = distance(p.rgb, c)
          if d < best {
            best = d
            index = j
          }
        }
        counts[index] += p.count
        for j in 0..<3 {
          sums[index][j] += p.rgb[j] * Double(p.count)
        }
      }
      var movement = 0.0
      for i in centers.indices where counts[i] > 0 {
        let next = sums[i].map { $0 / Double(counts[i]) }
        movement += distance(centers[i], next)
        centers[i] = next
      }
      if movement < 0.01 {
        break
      }
    }
    let total = points.reduce(0) { $0 + $1.count }
    var seen = Set<String>()
    var colors = centers.enumerated().map {
      PaletteColor(
        hex: hex($0.element), role: "", weight: Double(counts[$0.offset]) / Double(total),
        synthetic: nil)
    }
    .sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.hex < $1.hex }
    .filter { seen.insert($0.hex).inserted }
    var step = 1
    while colors.count < 5 {
      let offset = Double((step + 1) / 2 * 24 * (step % 2 == 1 ? 1 : -1))
      var value = hex(centers[0].map { $0 + offset })
      if seen.contains(value) {
        let base = Int(colors[0].hex.dropFirst(), radix: 16)!
        value = String(format: "#%06X", (base + step * 7919) % 0x1000000)
      }
      if seen.insert(value).inserted {
        colors.append(PaletteColor(hex: value, role: "", weight: 0, synthetic: true))
      }
      step += 1
    }
    for i in colors.indices {
      colors[i].role = i < 2 ? "primary" : "secondary"
    }
    return try normalize(colors)
  }
}

extension LocalPalette {
  /// 色板的文字输出：每行一色，带角色与占比，接到生图节点时模型能看懂主次。
  public static func text(_ colors: [PaletteColor]) -> String {
    colors.map { "\($0.hex) \($0.role) \(Int(($0.weight * 100).rounded()))%" }.joined(separator: "\n")
  }
}
