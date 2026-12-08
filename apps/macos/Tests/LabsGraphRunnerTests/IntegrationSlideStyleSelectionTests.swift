import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// 集成修正（2026-12-08，PC07b 开工核对发现）：样式节点改选方案后，下游 deck 必须用**当前选用**的方案，
/// 不能用运行器缓存里生成当时的首选（源 slideStyle.js `selectSlideStyle`）。回放夹具，结果标模拟。
final class IntegrationSlideStyleSelectionTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }

    func testDeckUsesCurrentlySelectedNonDefaultDirection() async throws {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/presentation"))
        let history = root.appendingPathComponent("apps/macos/.build/integration-tmp/style-select-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: history) }
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        for (role, id) in ["slideStyle": "pc05b-style", "deck": "pc05b-deck"] {
            entries[InMemoryCredentialStore.key(role: role, project: "4076")] = (id, .token("test"))
        }
        let context = RunContext(projectId: "4076", historyDirectory: history, alpha: transport,
                                 credentials: InMemoryCredentialStore(entries))
        var document = try XCTUnwrap(GraphTemplates.template("labs-presentation")).makeDocument()
        for index in document.nodes.indices {
            switch document.nodes[index].data.defId {
            case "io.brief": document.nodes[index].data.params["value"] = "品牌开放日演示"
            case "design.presentation": document.nodes[index].data.params["pageCount"] = 2
            default: break
            }
        }
        let style = try XCTUnwrap(document.nodes.first { $0.data.defId == "design.slideStyle" }).id
        let deck = try XCTUnwrap(document.nodes.first { $0.data.defId == "design.presentation" }).id
        let runner = WorkflowRunner(executors: StandardExecutors.all())

        let styled = await runner.runNode(style, document: document, context: context, observer: nil)
        XCTAssertEqual(styled.output.mock, true)
        let ok = (styled.output.result?["candidates"]?.arrayValue ?? []).filter { $0["ok"] == true }
        XCTAssertGreaterThanOrEqual(ok.count, 2, "夹具需要至少两个成功方案：\(styled.output.notes ?? "")")
        let first = try XCTUnwrap(ok.first?["id"]), second = try XCTUnwrap(ok.dropFirst().first?["id"])
        XCTAssertEqual(styled.output.ports["style"]?["direction"], first, "生成时默认首个成功方案")

        // 用户在节点上改选第二个方案（节点体写回 selectedDirection）。
        let index = try XCTUnwrap(document.nodes.firstIndex { $0.id == style })
        document.nodes[index].data.params.merge(styled.paramPatch.compactMapValues { $0 }) { _, new in new }
        document.nodes[index].data.params["selectedDirection"] = second

        let input = RunnerInputs.resolveSlideStyle(try XCTUnwrap(styled.output.ports["style"]), output: styled.output,
                                                   upstream: document.nodes[index])
        XCTAssertEqual(input["direction"], second)
        XCTAssertEqual(input["historyId"], styled.output.ports["style"]?["historyId"])

        let built = await runner.runNode(deck, document: document, context: context, observer: nil)
        XCTAssertNotEqual(built.output.status, .error, built.output.notes ?? "")
        XCTAssertEqual(built.output.mock, true)
        let body = try XCTUnwrap(transport.calls.last { $0.workflowId == "pc05b-deck" })
        let chosen = try XCTUnwrap(ok.dropFirst().first)
        XCTAssertEqual(body.input["style_name"], chosen["spec"]?["name"], "deck 读取的是用户改选的第二个方案")
        XCTAssertNotEqual(body.input["style_name"], ok.first?["spec"]?["name"])
    }
}
