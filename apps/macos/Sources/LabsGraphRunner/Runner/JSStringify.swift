import Foundation
import LabsGraphCore

/// 与 JavaScript `JSON.stringify` / 字符串处理一致的格式化工具。
/// 模拟试跑的确定性摘要、创意/风格/人物签名、发给平台的 `character_context` 等字段
/// 需要与网页版（apps/node-canvas，只读源）逐字节一致，不能用 Swift 的 JSONSerialization 替代。
///
/// 已知差异（对现有数据无影响，改动前请先核对源）：
/// - 对象键序：JS 按插入序；`JSONValue` 解码后丢失顺序。本类型对「构造出来的对象」要求调用方
///   用 `object(_:)` / `stringify(_:keyOrder:)` 显式给出键序；解码来的对象剩余键按字典序排在后，
///   与 JS 插入序不同（源码中需要逐字节一致的对象都是代码构造的，不受影响）。
/// - 非整数 Double 的极端指数格式（如 1e-7 与 1e-07）与 JS 不同；现有数据只含常规小数。
public enum JSStringify {

    /// JSON.stringify 的字符串字面量：只转义 `"`、`\` 与 U+0000–U+001F，非 ASCII 原样输出。
    public static func quoted(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: result += "\\\""
            case 0x5C: result += "\\\\"
            case 0x08: result += "\\b"
            case 0x09: result += "\\t"
            case 0x0A: result += "\\n"
            case 0x0C: result += "\\f"
            case 0x0D: result += "\\r"
            case 0...0x1F: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    /// JSON.stringify 的数字：整数不带小数点；其余用 Swift 最短回读形式（常规小数与 JS 一致）。
    public static func number(_ value: Double) -> String {
        if value.isFinite, value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        if value.isNaN || value.isInfinite { return "null" }  // JSON.stringify 对 NaN/Infinity 输出 null
        return String(value)
    }

    /// 任意 JSONValue 的 JSON.stringify。`keyOrder` 给出的键按序排在前面，其余键按字典序。
    public static func stringify(_ value: JSONValue, keyOrder: [String]? = nil) -> String {
        switch value {
        case .null, .bool: return value == .null ? "null" : (value.boolValue! ? "true" : "false")
        case .number(let n): return number(n)
        case .string(let s): return quoted(s)
        case .array(let items): return "[" + items.map { stringify($0, keyOrder: keyOrder) }.joined(separator: ",") + "]"
        case .object(let object):
            var keys: [String]
            if let keyOrder {
                let known = keyOrder.filter { object.keys.contains($0) }
                let rest = object.keys.filter { !keyOrder.contains($0) }.sorted()
                keys = known + rest
            } else {
                keys = object.keys.sorted()
            }
            // JS 的 JSON.stringify 会跳过 undefined/函数值；JSONValue 没有对应类型，全量输出。
            // keyOrder 递归下传：嵌套对象中的已知键同样按表排序（summarize 的信封形状会嵌套出现）。
            return "{" + keys.map { quoted($0) + ":" + stringify(object[$0]!, keyOrder: keyOrder) }.joined(separator: ",") + "}"
        }
    }

    /// 以显式键序构造对象并 stringify（对应 JS 的对象字面量，键序即书写顺序）。
    public static func object(_ pairs: [(String, JSONValue)]) -> String {
        "{" + pairs.map { quoted($0.0) + ":" + stringify($0.1) }.joined(separator: ",") + "}"
    }

    /// creativeReferences.js `referenceKey`：文本长度(UTF-16 码元)与两路 32 位哈希。
    public static func referenceKey(_ text: String) -> String {
        var a: UInt32 = 2_166_136_261
        var b: UInt32 = 5381
        for unit in text.utf16 {
            let value = UInt32(unit)
            a = (a ^ value) &* 16_777_619
            b = (b &* 33) ^ value
        }
        return "\(text.utf16.count):\(a):\(b)"
    }

    /// engine.js `hashString`：FNV 变体，逐 UTF-16 码元先异或后乘。
    public static func hashString(_ text: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for unit in text.utf16 {
            h = (h ^ UInt32(unit)) &* 16_777_619
        }
        return h
    }

    /// JS `String.prototype.trim`（White_Space + Line_Terminator，含 U+FEFF）。
    public static func trim(_ text: String) -> String {
        var view = text[...]
        while let first = view.first, first.isJSWhitespace { view = view.dropFirst() }
        while let last = view.last, last.isJSWhitespace { view = view.dropLast() }
        return String(view)
    }

    /// JS `slice(0, n)`：按 UTF-16 码元截取；落在代理对中间时用 U+FFFD 修复（JS 保留孤代理，无法表示）。
    public static func sliceUTF16(_ text: String, _ count: Int) -> String {
        let units = Array(text.utf16)
        guard units.count > count else { return text }
        return String(decoding: Array(units.prefix(count)), as: UTF16.self)
    }
}

extension Character {
    fileprivate var isJSWhitespace: Bool {
        switch self {
        case " ", "\t", "\n", "\u{B}", "\u{C}", "\r", "\u{A0}", "\u{1680}", "\u{2000}"..."\u{200A}",
             "\u{2028}", "\u{2029}", "\u{202F}", "\u{205F}", "\u{3000}", "\u{FEFF}":
            return true
        default:
            return false
        }
    }
}
