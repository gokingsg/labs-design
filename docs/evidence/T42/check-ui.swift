import AppKit
import ApplicationServices

func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
}
func text(_ element: AXUIElement, _ attribute: String) -> String { value(element, attribute) as? String ?? "" }
func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func all(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 18 else { return [] }
    return [element] + children(element).flatMap { all($0, depth: depth + 1) }
}
func label(_ element: AXUIElement) -> String {
    [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].map { text(element, $0) }.filter { !$0.isEmpty }.joined(separator: " | ")
}
guard let application = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "io.insea.labs-design" }) else { fatalError("未找到原生应用") }
let app = AXUIElementCreateApplication(application.processIdentifier)
guard AXIsProcessTrusted() else { fatalError("辅助功能不可用，不请求授权") }
let command = CommandLine.arguments.dropFirst().first ?? "list"
let match = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
application.activate(options: [.activateIgnoringOtherApps])
let elements = all(app)
if command == "press" {
    guard let button = elements.first(where: { text($0, kAXRoleAttribute) == kAXButtonRole && label($0).contains(match) }) else { fputs("未找到按钮：\(match)\n", stderr); exit(2) }
    let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
    print("按下 \(match)：\(result.rawValue)")
    if result != .success { exit(1) }
} else {
    for item in elements {
        let role = text(item, kAXRoleAttribute)
        if [kAXButtonRole, kAXStaticTextRole, kAXTextFieldRole, kAXWindowRole].contains(role) {
            print("\(role) | \(label(item))")
        }
    }
}
