import XCTest
import LabsGraphCore

final class GraphEditorTests: XCTestCase {
    private func node(_ id: String, _ definition: String = "io.image") -> GraphNode {
        GraphNode(id: id, position: .zero, data: NodeData(defId: definition))
    }

    private func wire(_ id: String, _ from: String, _ to: String, out: String = "image", input: String = "image") -> GraphEdge {
        GraphEdge(id: id, source: from, sourceHandle: out, target: to, targetHandle: input)
    }

    func testConnectionValidationAndTransactionalBatch() throws {
        let original = GraphDocument(nodes: [node("a"), node("b"), node("c"), node("t", "io.brief"), node("r", "M2")])
        var editor = GraphEditor(document: original)
        let a = wire("ab", "a", "b"), b = wire("cb", "c", "b"), r = wire("ar", "a", "r")
        XCTAssertTrue(try editor.apply(.batch([.connect(a), .batch([.connect(b), .connect(r)])])))
        let connected = editor.document
        for (command, reason) in [
            (GraphCommand.connect(wire("dup", "a", "b")), "连线重复。"),
            (.connect(wire("ab", "b", "c")), "连线重复。"),
            (.connect(wire("cycle", "b", "a")), "连线会形成环。"),
            (.connect(wire("self", "a", "a")), "连线会形成环。"),
            (.connect(wire("type", "t", "a", out: "text")), "连线端口类型不匹配。"),
            (.connect(wire("occupied", "b", "r")), "输入端口已有连线。"),
            (.connect(wire("port", "t", "a", out: "missing")), "连线端口不存在。"),
            (.connect(wire("node", "missing", "a")), "连线节点不存在。"),
            (.batch([.removeNodes(["a"]), .connect(r)]), "连线节点不存在。"),
            (.batch([.addNodes([node("new"), node("b")]), .disconnect(["ab"])]), "节点 ID 重复。"),
        ] {
            XCTAssertThrowsError(try editor.apply(command)) { XCTAssertEqual(($0 as? GraphRuleError)?.message, reason) }
            XCTAssertEqual(editor.document, connected)
        }
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.document, original)
        XCTAssertFalse(editor.undo())
        XCTAssertTrue(editor.redo())
        XCTAssertEqual(editor.document, connected)
        XCTAssertTrue(try editor.apply(.removeNodes(["a"])))
        XCTAssertEqual(editor.document.edges, [b])
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.document, connected)
    }

    func testCopyPasteRekeysInternalWiresAndOffsetsAsOneStep() throws {
        let original = GraphDocument(nodes: [node("ioimage_01"), node("b"), node("out", "io.output")],
            edges: [wire("e_04", "ioimage_01", "b"), wire("external", "b", "out", input: "result")])
        var editor = GraphEditor(document: original, ids: GraphIDGenerator(milliseconds: { 0 }))
        let clipboard = editor.copy(["ioimage_01", "b", "missing"])
        XCTAssertEqual(clipboard.edges.map(\.id), ["e_04"])
        let ids = editor.paste(clipboard, offset: CGPoint(x: 20, y: 30))
        XCTAssertEqual(ids, ["ioimage_02", "ioimage_03"])
        XCTAssertEqual(editor.document.nodes.suffix(2).map(\.position), [CGPoint(x: 20, y: 30), CGPoint(x: 20, y: 30)])
        XCTAssertEqual(editor.document.edges.last, wire("e_05", ids[0], ids[1]))
        let pasted = editor.document
        XCTAssertTrue(editor.undo())
        XCTAssertEqual(editor.document, original)
        XCTAssertFalse(editor.undo())
        XCTAssertTrue(editor.redo())
        XCTAssertEqual(editor.document, pasted)
    }

    func testHundredStepLimitAndViewportDoesNotAffectHistory() throws {
        var editor = GraphEditor(document: GraphDocument(nodes: [node("a")]))
        for i in 1...150 { XCTAssertTrue(try editor.apply(.moveNodes(["a": CGPoint(x: i, y: 0)]))) }
        let newest = editor.document.nodes
        let viewport = Viewport(x: 15, y: 20, zoom: 1.25)
        editor.setViewport(viewport)
        for _ in 0..<100 { XCTAssertTrue(editor.undo()) }
        XCTAssertFalse(editor.undo())
        XCTAssertEqual(editor.document.nodes.first?.position.x, 50)
        XCTAssertEqual(editor.document.viewport, viewport)
        XCTAssertFalse(try editor.apply(.batch([.moveNodes(["a": CGPoint(x: 51, y: 0)]), .moveNodes(["a": CGPoint(x: 50, y: 0)])])))
        for _ in 0..<100 { XCTAssertTrue(editor.redo()) }
        XCTAssertFalse(editor.redo())
        XCTAssertEqual(editor.document.nodes, newest)
        XCTAssertEqual(editor.document.viewport, viewport)
        XCTAssertTrue(editor.undo())
        XCTAssertTrue(try editor.apply(.resizeNode("a", CGSize(width: 150, height: 250))))
        XCTAssertFalse(editor.canRedo)
    }

    func testSeededSixHundredCommandsUndoToStartAndRedoToEnd() throws {
        var random = SeededRandom(state: 0xD3C0_00C1)
        let initial = GraphDocument(nodes: (0..<5).map { node("start_\($0)") })
        var editor = GraphEditor(document: initial)
        var steps = [initial]
        var kinds: Set<Int> = []
        var serial = 1
        // 75 个批次，每批 8 条实际改变内容的命令；批次一条历史，完整覆盖 600 条命令。
        for _ in 0..<75 {
            var sequential = GraphEditor(document: editor.document)
            var batch: [GraphCommand] = []
            while batch.count < 8 {
                let graph = sequential.document
                let kind = random.pick(8)
                let id = graph.nodes[random.pick(graph.nodes.count)].id
                let command: GraphCommand
                switch kind {
                case 0:
                    command = .addNodes([node("n_\(serial)")])
                case 1:
                    guard graph.nodes.count > 2 else { continue }
                    command = .removeNodes([id])
                case 2:
                    command = .moveNodes([id: CGPoint(x: serial, y: random.pick(500))])
                case 3:
                    command = .resizeNode(id, CGSize(width: 210 + serial, height: random.pick(300) + 50))
                case 4:
                    command = .setParams(id, ["seeded": .number(Double(serial)), "images": ["示例"]])
                case 5:
                    command = .setBypass([id], !(graph.nodes.first { $0.id == id }?.data.bypass ?? false))
                case 6:
                    let a = random.pick(graph.nodes.count - 1)
                    let b = a + 1 + random.pick(graph.nodes.count - a - 1)
                    let from = graph.nodes[a].id, to = graph.nodes[b].id
                    guard !graph.edges.contains(where: { $0.source == from && $0.target == to }) else { continue }
                    command = .connect(wire("e_\(serial)", from, to))
                default:
                    guard !graph.edges.isEmpty else { continue }
                    command = .disconnect([graph.edges[random.pick(graph.edges.count)].id])
                }
                serial += 1
                XCTAssertTrue(try sequential.apply(command))
                kinds.insert(kind)
                batch.append(command)
            }
            XCTAssertTrue(try editor.apply(.batch(batch)))
            XCTAssertEqual(editor.document, sequential.document)
            steps.append(editor.document)
        }
        XCTAssertEqual(kinds, Set(0..<8))
        XCTAssertEqual(serial - 1, 600)
        let final = editor.document
        for expected in steps.dropLast().reversed() { XCTAssertTrue(editor.undo()); XCTAssertEqual(editor.document, expected) }
        XCTAssertFalse(editor.undo()); XCTAssertEqual(editor.document, initial)
        for expected in steps.dropFirst() { XCTAssertTrue(editor.redo()); XCTAssertEqual(editor.document, expected) }
        XCTAssertFalse(editor.redo()); XCTAssertEqual(editor.document, final)
    }
}

private struct SeededRandom {
    var state: UInt64
    mutating func pick(_ count: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 32) % UInt64(count))
    }
}
