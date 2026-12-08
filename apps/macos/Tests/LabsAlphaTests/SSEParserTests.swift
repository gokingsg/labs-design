import XCTest
import LabsGraphCore
import LabsAlpha

// SSEParser 逐行照搬 workflow-stream.js，这里对照源行为逐项验证。
final class SSEParserTests: XCTestCase {
    private func feed(_ parser: inout SSEParser, _ text: String) -> [AlphaStreamEvent] {
        // 注意：不能用 String.split(separator: "\n") —— "\r\n" 在 Swift 里是单个字素簇，切不开。
        // 生产路径 bytes.lines 是字节级切分，无此问题；这里用 components 模拟。
        var events: [AlphaStreamEvent] = []
        for line in text.components(separatedBy: "\n") {
            if let event = parser.feed(line: line) { events.append(event) }
        }
        return events
    }

    func testEventNameAndMultiLineData() {
        var parser = SSEParser()
        // data: 多行以 \n 拼接；event: 名被记录；空行成帧。
        let events = feed(&parser, "event: node.completed\r\ndata: {\"id\":\"n1\",\ndata: \"request_id\":\"r-1\"}\n\n")
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].name, "node.completed")
        XCTAssertEqual(events[0].data["id"], "n1")
        XCTAssertEqual(parser.requestId, "r-1")
        // 后续帧不再覆盖 request_id（JS 的 requestId ||= ...）
        let more = feed(&parser, "data: {\"request_id\":\"r-2\",\"outputs\":{}}\n\n")
        XCTAssertEqual(more.count, 1)
        XCTAssertEqual(parser.requestId, "r-1")
    }

    func testDataFieldUnwrapAndInvalidLinesIgnored() {
        var parser = SSEParser()
        // message.data 为对象时取它（workflow-stream.js 的解包规则）
        let events = feed(&parser, "event: workflow.completed\ndata: {\"data\":{\"status\":\"succeeded\",\"outputs\":{\"a\":1}}}\n\n")
        XCTAssertEqual(events.first?.data["outputs"]?["a"], 1)
        // 无 data 负载的帧、非 JSON 负载、注释行都不产生事件
        let none = feed(&parser, "event: ping\n\n: 心跳\ndata: 这不是JSON\n\n\n")
        XCTAssertTrue(none.isEmpty)
    }

    func testTrailingPendingDataAtEOF() {
        var parser = SSEParser()
        // 流在末尾没有空行：finish() 冲刷 pending data（workflow-stream.js 末尾分支）
        let events = feed(&parser, "data: {\"message\":\"未完成\"}")
        XCTAssertTrue(events.isEmpty)
        let flushed = parser.finish()
        XCTAssertEqual(flushed?.data["message"], "未完成")
    }
}
