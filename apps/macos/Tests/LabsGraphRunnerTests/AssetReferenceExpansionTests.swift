import Foundation
import LabsGraphCore
import LabsGraphRunner
import XCTest

final class AssetReferenceExpansionTests: XCTestCase {
    private let local = "asset:project/ast_a"
    private let common = "asset:library/ast_b"
    private let image = "data:image/png;base64,AA=="

    func testNestedParamsAndSharedCacheLeaveOtherFieldsAlone() throws {
        let first = GraphNode(id: "ref", position: .zero, data: .init(defId: "io.image", params: [
            "images": [.object(["url": .string(local), "dataUrl": .string(common), "deep": [.array([.string(local), 42, .null])]])],
            local: "键不展开"
        ], extra: ["note": .string(common)]), extra: ["note": .string(local)])
        let second = GraphNode(id: "other", position: .zero, data: .init(defId: "io.image", params: ["value": .string(local)]))
        let edge = GraphEdge(id: "e", source: "ref", sourceHandle: "image", target: "other", targetHandle: "image",
                             extra: ["note": "asset:ignored/edge"])
        let graph = GraphDocument(nodes: [first, second], edges: [edge], viewport: .init(x: 3, y: 4, zoom: 2),
                                  extra: ["note": "asset:ignored/document"])
        XCTAssertEqual(AssetReferenceExpansion.references(in: graph), [local, common])
        var calls: [String: Int] = [:]
        let expanded = try AssetReferenceExpansion.expand(graph) { reference in
            calls[reference, default: 0] += 1
            return reference == local ? image : "data:image/jpeg;base64,AA=="
        }
        XCTAssertEqual(calls, [local: 1, common: 1])
        var expected = graph
        expected.nodes[0].data.params["images"] = [.object(["url": .string(image), "dataUrl": "data:image/jpeg;base64,AA==",
                                                           "deep": [.array([.string(image), 42, .null])]])]
        expected.nodes[1].data.params["value"] = .string(image)
        XCTAssertEqual(expanded, expected)
        XCTAssertEqual(graph.nodes[1].data.params["value"], .string(local))
    }

    func testNoReferencesReturnsUnchangedWithoutCallingResolver() throws {
        let graph = GraphDocument(nodes: [.init(id: "ref", position: .zero, data: .init(defId: "io.image", params: [
            "value": .string(image), "label": "不展开 asset:library/ast_b"
        ]))])
        XCTAssertTrue(AssetReferenceExpansion.references(in: graph).isEmpty)
        XCTAssertEqual(try AssetReferenceExpansion.expand(graph) { _ in XCTFail("不应调用解析器"); return "" }, graph)
    }

    func testFailureIncludesNodeTitleAndOriginalError() throws {
        struct Missing: LocalizedError { var errorDescription: String? { "文件已删除" } }
        let node = GraphNode(id: "broken", position: .zero, data: .init(defId: "io.image", params: ["images": [.string(local)]]))
        let graph = GraphDocument(nodes: [node])
        let title = try XCTUnwrap(NodeCatalog.standard.definition("io.image")?.title)
        XCTAssertThrowsError(try AssetReferenceExpansion.expand(graph) { _ in throw Missing() }) { error in
            XCTAssertEqual(error.localizedDescription, "节点「\(title)」：文件已删除")
            let failure = error as? AssetReferenceExpansion.Failure
            XCTAssertEqual(failure?.nodeID, node.id)
            XCTAssertEqual(failure?.reference, local)
            XCTAssertTrue(failure?.underlyingError is Missing)
        }
        XCTAssertEqual(graph.nodes, [node])
    }
}
