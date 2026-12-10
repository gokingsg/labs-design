import XCTest
import LabsAlpha
import LabsGraphCore
@testable import LabsGraphRunner

/// 附加端口（负责人决定 2026-12-10）：可执行节点末尾自动多一个「附加」输入，接上再多一个，最多 5 个；
/// 只收文字和图片，文字并入提示、图片并入参考图，节点用不上的写进结果说明。
final class ExtraPortsTests: XCTestCase {
    private func node(_ id: String, _ def: String, params: [String: JSONValue] = [:]) -> GraphNode {
        GraphNode(id: id, position: .zero, data: NodeData(defId: def, params: params))
    }
    private func edge(_ from: String, _ fromPort: String, _ to: String, _ toPort: String) -> GraphEdge {
        GraphEdge(id: "\(from)-\(to)-\(toPort)", source: from, sourceHandle: fromPort, target: to, targetHandle: toPort)
    }

    func testPortsGrowWithConnectionsUpToFive() {
        let registry = NodeCatalog.standard
        let m1 = node("m1", "M1")
        XCTAssertEqual(registry.definition(for: m1, edges: [])?.inputs.map(\.name), ["brief", "refs", "style", "extra1"])
        var edges = [edge("a", "text", "m1", "extra1")]
        XCTAssertEqual(registry.definition(for: m1, edges: edges)?.inputs.suffix(2).map(\.name), ["extra1", "extra2"])
        edges += (2...5).map { edge("a\($0)", "text", "m1", "extra\($0)") }
        XCTAssertEqual(registry.definition(for: m1, edges: edges)?.inputs.filter { ExtraPorts.index($0.name) != nil }.count, 5, "最多 5 个")
        for id in ["io.brief", "io.image", "io.style", "design.palette", "io.output", "io.m1lab"] {
            XCTAssertEqual(registry.definition(for: node("n", id), edges: [])?.inputs, registry.definition(id)?.inputs, "\(id) 不加附加端口")
        }
    }

    func testExtraAcceptsOnlyTextAndImage() throws {
        var editor = GraphEditor(document: GraphDocument(nodes: [node("b", "io.brief", params: ["value": "中秋"]), node("m1", "M1")]))
        XCTAssertNoThrow(try editor.apply(.connect(edge("b", "text", "m1", "extra1"))))
        XCTAssertNoThrow(try editor.apply(.connect(edge("b", "text", "m1", "extra2"))), "接上后多出 extra2")
        XCTAssertFalse(NodeCatalog.standard.compatible(.slideStyle, .extra))
        XCTAssertFalse(NodeCatalog.standard.compatible(.config, .extra))
        XCTAssertThrowsError(try editor.apply(.connect(edge("b", "text", "m1", "extra9"))), "超出 5 个的端口不存在")
    }

    func testDanglingPaletteEdgeDroppedOnLoad() {
        var document = GraphDocument(nodes: [node("p", "design.palette"), node("s", "design.slideStyle"), node("m1", "M1")],
                                     edges: [edge("p", "palette", "s", "palette"), edge("p", "text", "m1", "extra1")])
        XCTAssertEqual(NodeCatalog.standard.droppingDanglingEdges(&document), 1)
        XCTAssertEqual(document.edges.map(\.targetHandle), ["extra1"], "色板的文字输出接到附加端口仍保留")
    }

    func testExtraInputsCollectTextAndImages() {
        let inputs: [String: [PortInput]] = [
            "extra2": [PortInput(value: .array(["data:image/png;base64,AAAA", ["kind": "file", "fileId": "f1"]]), sourceNode: "img", sourcePort: "image", mock: false)],
            "extra1": [PortInput(value: "#124176 主色 45%", sourceNode: "p", sourcePort: "text", mock: false)],
            "brief": [PortInput(value: "不算附加", sourceNode: "b", sourcePort: "text", mock: false)],
        ]
        let extras = ExtraInputs(inputs)
        XCTAssertEqual(extras.texts, ["#124176 主色 45%"])
        XCTAssertEqual(extras.images.count, 2)
        XCTAssertEqual(extras.appending(to: "中秋海报"), "中秋海报\n\n附加要求：\n#124176 主色 45%")
        XCTAssertEqual(extras.appending(to: " "), "#124176 主色 45%")
        XCTAssertEqual(extras.ignoredNote(usesText: true, usesImages: false), "附加端口的图片未使用：此节点不接收这类输入。")
        XCTAssertNil(extras.ignoredNote(usesText: true, usesImages: true))
    }

    /// 运行时附加端口的值按连线送进执行器；节点用不上的内容写进结果说明。
    func testRunnerDeliversExtrasAndNotesUnusedOnes() async throws {
        final class Recorder: NodeExecutor, @unchecked Sendable {
            var inputs: [String: [PortInput]] = [:]
            func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
                self.inputs = inputs
                return NodeOutput(status: .done, ports: ["image": "data:image/png;base64,AAAA"], notes: "完成。", mock: false)
            }
        }
        let recorder = Recorder()
        let runner = WorkflowRunner(executors: ["vectorize": recorder], configuration: .init(mockDelays: false))
        let document = GraphDocument(nodes: [node("b", "io.brief", params: ["value": "保留线条"]),
                                             node("img", "io.image", params: ["value": "data:image/png;base64,AAAA"]),
                                             node("v", "image.vectorize")],
                                     edges: [edge("img", "image", "v", "image"), edge("b", "text", "v", "extra1")])
        let root = FileManager.default.temporaryDirectory
        let context = RunContext(projectId: "p", historyDirectory: root, alpha: MockAlphaTransport(fixtures: [:]))
        let outcome = await runner.run(document: document, mode: .live, context: context)
        XCTAssertEqual(recorder.inputs["extra1"]?.first?.value, "保留线条")
        XCTAssertEqual(outcome.outputs["v"]?.notes, "完成。\n附加端口的文字未使用：此节点不接收这类输入。")
    }

    /// 线上分离工作流把主体描述直接当成要提取 / 移除的元素：附加文字不并入，只在说明里提示。
    func testSeparationIgnoresExtraText() {
        XCTAssertEqual(ExtraInputs.usage["image.separate"]?.text, false)
        XCTAssertEqual(ExtraInputs.usage["image.separate"]?.images, false)
        let extras = ExtraInputs(["extra1": [PortInput(value: "#124176 主色 45%", sourceNode: "p", sourcePort: "text", mock: false)]])
        XCTAssertEqual(extras.ignoredNote(usesText: false, usesImages: false), "附加端口的文字未使用：此节点不接收这类输入。")
    }
}
