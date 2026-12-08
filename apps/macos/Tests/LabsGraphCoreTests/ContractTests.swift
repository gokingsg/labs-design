import XCTest
import LabsGraphCore

// PC00 占位测试：契约可编译、网页版草稿形状可往返。完整黄金样例由 PC01 补充。
final class ContractTests: XCTestCase {
    /// 与网页版 App.jsx 持久化写出的结构一致：无 schemaVersion，连线是原样的 React Flow 对象。
    private let webDraft = """
    {"nodes":[
      {"id":"iobrief_m1a","type":"sea","position":{"x":60,"y":160},"style":{"width":248},
       "data":{"defId":"io.brief","params":{"text":"年会主视觉"},"bypass":false}},
      {"id":"labm1_m1b","type":"lab","position":{"x":360.5,"y":140},"style":{"width":340},"width":352,"height":410,
       "data":{"defId":"lab.m1","params":{},"bypass":true,"status":"done","output":{"x":1}}}
    ],
    "edges":[{"id":"e_m1c","source":"iobrief_m1a","sourceHandle":"text","target":"labm1_m1b","targetHandle":"brief","type":"default","selected":true}],
    "viewport":{"x":-12,"y":40,"zoom":0.8}}
    """

    func testWebDraftDecodesAndRoundTrips() throws {
        let document = try JSONDecoder().decode(GraphDocument.self, from: Data(webDraft.utf8))
        XCTAssertEqual(document.schemaVersion, 1, "网页版草稿没有 schemaVersion，应视为 1")
        XCTAssertEqual(document.nodes.count, 2)
        XCTAssertEqual(document.nodes[1].position, CGPoint(x: 360.5, y: 140))
        XCTAssertEqual(document.nodes[1].width, 352)
        XCTAssertTrue(document.nodes[1].data.bypass)
        XCTAssertEqual(document.nodes[0].data.params["text"], "年会主视觉")
        XCTAssertNil(document.nodes[1].data.extra["status"], "运行态不入盘")
        XCTAssertEqual(document.edges[0].extra["type"], "default", "React Flow 连线的未知字段应保留")
        XCTAssertNil(document.edges[0].extra["selected"], "选中态不入盘")
        XCTAssertEqual(document.viewport, Viewport(x: -12, y: 40, zoom: 0.8))

        let again = try JSONDecoder().decode(GraphDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(again, document)
        let encoded = try JSONValue.parse(JSONEncoder().encode(document))
        XCTAssertEqual(encoded["schemaVersion"], 1)
        XCTAssertEqual(encoded["nodes"]?.arrayValue?[0]["position"], ["x": 60, "y": 160], "position 应编码为 {x, y} 而非数组")
    }

    func testRejectsNewerSchemaAndMissingNodes() {
        XCTAssertThrowsError(try JSONDecoder().decode(GraphDocument.self, from: Data(#"{"schemaVersion":2,"nodes":[]}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(GraphDocument.self, from: Data(#"{"edges":[]}"#.utf8)))
    }

    func testPortCompatibilityMatchesRegistryJS() {
        let registry = StaticNodeRegistry([NodeDefinition(id: "io.brief", title: "Brief", group: "输入")])
        XCTAssertTrue(registry.compatible(.image, .image))
        XCTAssertTrue(registry.compatible(.any, .text))
        XCTAssertTrue(registry.compatible(.mask, .any))
        XCTAssertFalse(registry.compatible(.image, .text))
        XCTAssertEqual(registry.definition("io.brief")?.defaultWidth, 208)
        XCTAssertNil(registry.definition("missing"))
    }
}
