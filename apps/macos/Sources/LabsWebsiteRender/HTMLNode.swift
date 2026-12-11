// 节点名与属性名由渲染器提供；所有用户数据只能进入文本或属性值。
indirect enum HTMLNode {
    case element(String, [(String, String)], [HTMLNode])
    case text(String)

    static func tag(_ name: String, _ attributes: [(String, String)] = [], _ children: [HTMLNode] = []) -> Self {
        .element(name, attributes, children)
    }

    static func copy(_ name: String, _ attributes: [(String, String)], _ value: String) -> Self {
        .tag(name, attributes, [.text(value)])
    }

    static func copy(_ name: String, _ value: String) -> Self {
        .copy(name, [], value)
    }

    func serialize() -> String {
        var output = ""
        append(to: &output, depth: 0)
        return output
    }

    private func append(to output: inout String, depth: Int) {
        switch self {
        case .text(let text):
            output += Self.escape(text, attribute: false)
        case .element(let name, let attributes, let children):
            let indent = String(repeating: "  ", count: depth)
            output += "<\(name)"
            for (key, value) in attributes {
                output += " \(key)=\"\(Self.escape(value, attribute: true))\""
            }
            output += ">"
            if ["meta", "link", "img", "hr"].contains(name) { return }
            let preservesInline = ["title", "h1", "h2", "h3", "p", "a", "summary", "blockquote"].contains(name)
            let multiline = !preservesInline && children.contains { if case .element = $0 { true } else { false } }
            for child in children {
                if multiline { output += "\n" + indent + "  " }
                child.append(to: &output, depth: depth + 1)
            }
            if multiline { output += "\n" + indent }
            output += "</\(name)>"
        }
    }

    private static func escape(_ value: String, attribute: Bool) -> String {
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\"" where attribute: escaped += "&quot;"
            case "'" where attribute: escaped += "&#39;"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }
}
