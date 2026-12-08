import Foundation

/// 与 creativeReferences.js 的 referenceKey 使用相同的 JSON 键序和 UTF-16 哈希。
public enum PaletteReferenceKey {
  private static func jsonString(_ value: String) -> String {
    var result = "\""
    for scalar in value.unicodeScalars {
      switch scalar.value {
      case 0x22:
        result += "\\\""
      case 0x5C:
        result += "\\\\"
      case 0x08:
        result += "\\b"
      case 0x09:
        result += "\\t"
      case 0x0A:
        result += "\\n"
      case 0x0C:
        result += "\\f"
      case 0x0D:
        result += "\\r"
      case 0...0x1F:
        result += String(format: "\\u%04x", scalar.value)
      default:
        result.unicodeScalars.append(scalar)
      }
    }
    return result + "\""
  }

  public static func make(imageURL: String, project: String) -> String {
    let text =
      "{\"image\":{\"url\":" + jsonString(imageURL)
      + ",\"source\":null},\"project\":" + jsonString(project) + ",\"version\":1}"
    var a: UInt32 = 2_166_136_261
    var b: UInt32 = 5381
    for unit in text.utf16 {
      let value = UInt32(unit)
      a = (a ^ value) &* 16_777_619
      b = (b &* 33) ^ value
    }
    return "\(text.utf16.count):\(a):\(b)"
  }
}
