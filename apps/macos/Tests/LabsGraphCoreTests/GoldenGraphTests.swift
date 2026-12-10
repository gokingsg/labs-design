import XCTest
import LabsGraphCore

final class GoldenGraphTests: XCTestCase {
    private let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/fixtures/graph")

    private func data(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name + ".json")) }
    private func fixture<T: Decodable>(_ name: String, as type: T.Type) throws -> T { try JSONDecoder().decode(type, from: data(name)) }

    func testEveryNodeDefinitionAndCompatibilityPair() throws {
        struct Row: Decodable {
            let id, title, group, kind, summary: String
            let boundary: String?
            let inputs, outputs: [PortSpec]
            let defaultParams: [String: JSONValue]
            let param: [String: JSONValue]?
            let executor: String
            let role: String?
            let defaultWidth: Double
            let component: String
            let `internal`: Bool
        }
        struct Golden: Decodable {
            let count: Int
            let definitions: [Row]
            let types: [PortType]
            let compatibility: [[Bool]]
        }
        let golden = try fixture("catalog", as: Golden.self)
        let registry = NodeCatalog.standard
        XCTAssertEqual(registry.all.count, golden.count)
        XCTAssertEqual(registry.all.map(\.id), golden.definitions.map(\.id))
        for row in golden.definitions {
            let param = try row.param.map { p in
                ParamSpec(key: try XCTUnwrap(p["key"]?.stringValue), label: try XCTUnwrap(p["label"]?.stringValue),
                          kind: try XCTUnwrap(p["kind"]?.stringValue), placeholder: p["placeholder"]?.stringValue,
                          accept: p["accept"]?.stringValue, multi: p["multi"]?.boolValue ?? false,
                          extra: p.filter { !["key", "label", "kind", "placeholder", "accept", "multi"].contains($0.key) })
            }
            let executor: Executor
            switch row.executor {
            case "alpha": executor = .alpha(role: try XCTUnwrap(row.role))
            case "local": executor = .local
            case "unavailable": executor = .unavailable
            default: XCTFail("未知执行方：\(row.executor)"); continue
            }
            // 2026-12-10 起原生节点目录与源项目分叉（docs/04）：这几个节点的端口按负责人决定改过，另行断言。
            if Self.divergedFromSource.contains(row.id) { continue }
            XCTAssertEqual(registry.definition(row.id), NodeDefinition(
                id: row.id, title: row.title, group: row.group, kind: row.kind, summary: row.summary,
                boundary: row.boundary, inputs: row.inputs, outputs: row.outputs, defaultParams: row.defaultParams,
                param: param, executor: executor, defaultWidth: row.defaultWidth), row.id)
            XCTAssertEqual(NodeCatalog.isInternal(row.id), row.internal, row.id)
            let node = NodeCatalog.makeNode(definitionID: row.id, position: .zero, ids: GraphIDGenerator(milliseconds: { 0 }))
            XCTAssertEqual(node.type, row.component, row.id)
            XCTAssertEqual(node.style?.width, row.defaultWidth, row.id)
            XCTAssertEqual(node.data.params, row.defaultParams, row.id)
        }
        XCTAssertEqual(Set(golden.types), Set(PortType.allCases).subtracting([.extra]), "附加端口类型是原生新增")
        XCTAssertEqual(golden.types.map { from in golden.types.map { registry.compatible(from, $0) } }, golden.compatibility)
        // 分叉部分：色板以图片和文字输出；PPT 样式不再有色板输入；附加端口只收文字和图片。
        XCTAssertEqual(registry.definition("design.palette")?.outputs.map(\.name), ["image", "text"])
        XCTAssertEqual(registry.definition("design.palette")?.outputs.map(\.type), [.image, .text])
        for id in ["design.slideStyle", "design.slideStyleAuto"] {
            XCTAssertEqual(registry.definition(id)?.inputs.map(\.name), ["brief", "refs"], id)
        }
        XCTAssertFalse(registry.all.contains { $0.inputs.contains { $0.type == .palette } || $0.outputs.contains { $0.type == .palette } },
                       "色板不再作为端口类型")
        XCTAssertEqual(PortType.allCases.filter { registry.compatible($0, .extra) }.sorted { $0.rawValue < $1.rawValue }, [.brief, .image, .text])
    }

    static let divergedFromSource: Set<String> = ["design.palette", "design.slideStyle", "design.slideStyleAuto"]

    func testIDFormatAndCounter() throws {
        struct Row: Decodable { let prefix: String?; let id: String }
        struct Golden: Decodable { let epoch: Int64; let samples: [Row] }
        let golden = try fixture("ids", as: Golden.self)
        let generator = GraphIDGenerator(milliseconds: { golden.epoch })
        XCTAssertEqual(golden.samples.map { generator.nextId($0.prefix) }, golden.samples.map(\.id))
    }

    func testTopologicalOrderAndCycleProbes() throws {
        struct Result: Decodable { let ok: Bool; let order: [String]?; let error: String? }
        struct Probe: Decodable { let from, to: String; let expected: Bool }
        struct Row: Decodable { let ids: [String]; let edges: [GraphEdge]; let topology: Result; let cycles: [Probe] }
        for row in try fixture("rules", as: [Row].self) {
            let nodes = row.ids.map { GraphNode(id: $0, position: .zero, data: NodeData(defId: "io.image")) }
            if row.topology.ok {
                XCTAssertEqual(try GraphRules.topoSort(nodes: nodes, edges: row.edges), row.topology.order)
            } else {
                XCTAssertThrowsError(try GraphRules.topoSort(nodes: nodes, edges: row.edges)) {
                    XCTAssertEqual(($0 as? GraphRuleError)?.message, row.topology.error)
                }
            }
            for probe in row.cycles {
                XCTAssertEqual(GraphRules.wouldCycle(edges: row.edges, from: probe.from, to: probe.to), probe.expected,
                               "\(row.ids)：\(probe.from) → \(probe.to)")
            }
        }
    }

    func testBypassPreservesBlockedLinesAndVirtualEdgeOrder() throws {
        struct Custom: Decodable { let id: String; let inputs, outputs: [PortSpec] }
        struct Row: Decodable {
            let name: String
            let nodes: [GraphNode]
            let edges: [GraphEdge]
            let unavailable: Set<String>
            let custom: Custom?
            let expected: [[String: JSONValue]]
            let active, unblocked: [String]
        }
        for row in try fixture("bypass", as: [Row].self) {
            var definitions = NodeCatalog.standard.all
            if let custom = row.custom {
                definitions.append(NodeDefinition(id: custom.id, title: "测试中转", group: "fixture", inputs: custom.inputs, outputs: custom.outputs))
            }
            let registry = StaticNodeRegistry(definitions)
            let draft = GraphDocument(nodes: row.nodes, edges: row.edges)
            let actual = GraphRules.executionGraph(draft, registry: registry, unavailableNodeIDs: row.unavailable, keepBlocked: true)
            XCTAssertEqual(actual.nodes.map(\.id), row.active, row.name)
            let unblocked = GraphRules.executionGraph(draft, registry: registry, unavailableNodeIDs: row.unavailable)
            XCTAssertEqual(unblocked.edges.map(\.id), row.unblocked, row.name)
            XCTAssertEqual(try GraphRules.topoSort(nodes: actual.nodes, executionEdges: actual.edges),
                           try GraphRules.topoSort(nodes: unblocked.nodes, executionEdges: unblocked.edges), row.name)
            XCTAssertEqual(actual.edges.map { e in
                var object = e.extra
                object["id"] = .string(e.id)
                object["source"] = e.source.map(JSONValue.string) ?? .null
                object["sourceHandle"] = e.sourceHandle.map(JSONValue.string) ?? .null
                object["target"] = .string(e.target)
                object["targetHandle"] = e.targetHandle.map(JSONValue.string) ?? .null
                return object
            }, row.expected, row.name)
        }
    }

    func testCompilerMatchesErrorTextAndFullPublishedDefinition() throws {
        struct Node: Decodable { let id, defId: String; let params: [String: JSONValue] }
        struct Row: Decodable {
            let name: String
            let nodes: [Node]
            let edges: [GraphEdge]
            let expected: JSONValue?
            let error: String?
        }
        for row in try fixture("compile", as: [Row].self) {
            let draft = GraphDocument(nodes: row.nodes.map {
                GraphNode(id: $0.id, position: .zero, data: NodeData(defId: $0.defId, params: $0.params))
            }, edges: row.edges)
            if let error = row.error {
                XCTAssertThrowsError(try GraphCompiler.compileGraph(draft), row.name) {
                    XCTAssertEqual(($0 as? GraphRuleError)?.message, error, row.name)
                }
            } else {
                let expected = try XCTUnwrap(row.expected, row.name)
                let definition = try GraphCompiler.compileGraph(draft)
                XCTAssertEqual(try JSONValue.parse(JSONEncoder().encode(definition)), expected, row.name)
            }
        }
    }

    func testTemplatesAndWebDraftRoundTrip() throws {
        struct Row: Decodable { let id, name, summary: String; let draft: JSONValue }
        let golden = try fixture("templates", as: [Row].self)
        XCTAssertEqual(GraphTemplates.all.map(\.id), golden.map(\.id))
        let epoch = try XCTUnwrap(JSONValue.parse(data("ids"))["epoch"]?.doubleValue)
        let generator = GraphIDGenerator(milliseconds: { Int64(epoch) })
        for _ in 0..<5 { _ = generator.nextId() } // 与同一 JS 工厂实例的 ID 夹具序列衔接。
        for row in golden {
            let template = try XCTUnwrap(GraphTemplates.template(row.id))
            XCTAssertEqual(template.name, row.name)
            XCTAssertEqual(template.summary, row.summary)
            let draft = try GraphDocument.decodeDraft(data: JSONEncoder().encode(row.draft))
            let generated = template.makeDocument(ids: generator)
            XCTAssertEqual(draft.nodes, generated.nodes, row.id)
            XCTAssertEqual(draft.edges, generated.edges, row.id)
            var expected = try XCTUnwrap(row.draft.objectValue)
            expected["schemaVersion"] = 1
            let encoded = try draft.encodeDraft()
            XCTAssertEqual(try JSONValue.parse(encoded), .object(expected), row.id)
            XCTAssertEqual(try GraphDocument.decodeDraft(data: encoded).encodeDraft(), encoded, row.id)
        }
    }

    func testDraftPreservesUnknownFieldsAndExplicitNullHandles() throws {
        let data = Data(#"{"nodes":[{"id":"a","type":"sea","position":{"x":0,"y":1},"style":{"width":300,"opacity":0.75},"data":{"defId":"io.image","params":{"images":["data:image/png;base64,AA==",null]},"bypass":false,"other":{"v":true}},"extent":"parent"}],"edges":[{"id":"w","source":"a","target":"b","sourceHandle":null,"animated":true}],"viewport":{"x":-12,"y":5,"zoom":0.8},"meta":{"version":2}}"#.utf8)
        var expected = try XCTUnwrap(JSONValue.parse(data).objectValue)
        expected["schemaVersion"] = 1
        let draft = try GraphDocument.decodeDraft(data: data)
        XCTAssertEqual(try JSONValue.parse(draft.encodeDraft()), .object(expected))
        var updated = draft
        updated.nodes[0].data.extra["status"] = "done"
        updated.nodes[0].data.extra["output"] = ["例": 1]
        updated.edges[0].extra["selected"] = true
        XCTAssertEqual(try JSONValue.parse(updated.encodeDraft()), .object(expected))
        XCTAssertThrowsError(try GraphDocument.decodeDraft(data: Data(#"{"schemaVersion":1e30,"nodes":[]}"#.utf8)))
    }
}
