import Foundation
import LabsGraphCore

/// 工作流 SSE 流的增量解析器，逐行照搬 node-canvas `server/workflow-stream.js` 的
/// `readWorkflowStream`：`event:` 记名、`data:` 累积、空行成帧、负载 JSON 解析、
/// `data` 字段为对象/数组时取它否则取整条消息、`request_id` 取首帧值。
/// 终止判定不在此处，统一走契约 `AlphaStreamEvent.terminalResult`（docs/19 §3.4）。
public struct SSEParser: Sendable {
    /// 到目前为止帧里出现的第一个 `request_id`（对应 JS 的 `requestId ||= data.request_id`）。
    public private(set) var requestId: String?

    private var eventName = ""
    private var dataLines: [String] = []

    public init() {}

    /// 喂入一行（不含换行符）。空行触发成帧；返回解析出的一帧，或 nil（注释行、心跳等）。
    public mutating func feed(line raw: String) -> AlphaStreamEvent? {
        // JS: pending.slice(0,newline).replace(/\r$/,'')
        let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
        if line.isEmpty { return frame() }
        if line.hasPrefix("event:") {
            eventName = line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        } else if line.hasPrefix("data:") {
            dataLines.append(trimStart(String(line.dropFirst(5))))
        }
        return nil
    }

    /// 流结束时调用：冲刷尚未成帧的数据（对应 JS 末尾对 pending `data:` 的处理 + 最后一次 frame()）。
    public mutating func finish() -> AlphaStreamEvent? { frame() }

    private mutating func frame() -> AlphaStreamEvent? {
        let name = eventName
        let payload = dataLines.joined(separator: "\n")
        eventName = ""
        dataLines = []
        guard !payload.isEmpty else { return nil }
        guard let message = try? JSONValue.parse(Data(payload.utf8)) else { return nil }
        // JS: message.data && typeof message.data === 'object' ? message.data : message
        // （JS 中数组也是 'object'，故对象与数组都算）
        let data: JSONValue
        if let inner = message["data"], inner.objectValue != nil || inner.arrayValue != nil {
            data = inner
        } else {
            data = message
        }
        if requestId == nil { requestId = data["request_id"]?.stringValue }
        return AlphaStreamEvent(name: name, data: data)
    }
}

private func trimStart(_ string: String) -> String {
    var view = string[...]
    while let first = view.first, first == " " || first == "\t" { view = view.dropFirst() }
    return String(view)
}
