import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// PC05a 九个图像类执行器的回放测试。
/// 一律走 `MockAlphaTransport`（`tests/fixtures/alpha/image/`），输出 `mock == true`（AGENTS 硬规则 4）；
/// 同时断言传给平台的请求体（`transport.calls`）与参数写回。
final class PC05aExecutorTests: XCTestCase {
    private var root: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
    }
    /// 4×4 PNG（与夹具 candidates 同一张，手写样例）。
    private static let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"
    private static var dataURL: String { "data:image/png;base64," + pngBase64 }

    private struct Rig {
        let runner: WorkflowRunner
        let transport: MockAlphaTransport
        let context: RunContext
        let history: URL
    }

    private func makeRig(unified: Bool = false) throws -> Rig {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        let roles = ["generate": "wf-gen-1", "refine": "wf-ref-1", "creative": "wf-cre-1",
                     "style": "wf-sty-1", "illustration": "wf-ill-1", "rationale": "wf-rat-1",
                     "fusion": "wf-fus-1", "separation": "wf-sep-1", "vectorize": "wf-vec-1"]
        for (role, id) in roles {
            entries[InMemoryCredentialStore.key(role: role, project: "4076")] = (id, .token("tok-" + role))
        }
        if unified {
            entries[InMemoryCredentialStore.key(role: "canvas", project: "4076")] = ("wf-canvas-1", .token("tok-canvas"))
        }
        let history = FileManager.default.temporaryDirectory
            .appendingPathComponent("pc05a-executor-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        let context = RunContext(projectId: "4076", historyDirectory: history,
                                 alpha: transport, credentials: InMemoryCredentialStore(entries))
        return Rig(runner: WorkflowRunner(executors: ImageSupport.imageExecutors()),
                   transport: transport, context: context, history: history)
    }

    private static func node(_ id: String, _ defId: String, _ params: [String: JSONValue] = [:]) -> GraphNode {
        GraphNode(id: id, position: .zero, data: NodeData(defId: defId, params: params))
    }

    private static func edge(_ id: String, _ from: String, _ fromPort: String, _ to: String, _ toPort: String) -> GraphEdge {
        GraphEdge(id: id, source: from, sourceHandle: fromPort, target: to, targetHandle: toPort)
    }

    // MARK: - M1 主视觉生成

    func testGenerateReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let brief = "2026 年会主视觉，主题「同行」。"
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": .string(brief)]),
            Self.node("m1", "M1"),
        ], edges: [Self.edge("e1", "b1", "text", "m1", "brief")])
        let result = await rig.runner.runNode("m1", document: document, context: rig.context)
        let output = result.output
        XCTAssertEqual(output.status, .done, "M1 真实生成结果记为完成")
        XCTAssertTrue(output.mock, "回放结果必须标模拟")
        XCTAssertEqual(output.notes?.hasPrefix("alphamate workflow"), true, "说明只写工作流与耗时：\(output.notes ?? "")")

        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-gen-1")
        XCTAssertEqual(call?.input["brief"]?.stringValue, brief)
        XCTAssertNil(call?.input["mode"], "非统一工作流不带 mode 字段")
        XCTAssertNotNil(call?.input["count"])

        let value = try XCTUnwrap(output.result)
        XCTAssertEqual(value["real"]?.boolValue, true)
        XCTAssertEqual(value["module"]?.stringValue, "M1")
        XCTAssertEqual(value["plan"]?.stringValue, "方向：蓝金年会主视觉")
        XCTAssertEqual(value["titles"]?.arrayValue?.count, 2)
        XCTAssertEqual(value["candidates"]?.arrayValue?.count, 2)

        let patched = try XCTUnwrap(result.paramPatch["value"] ?? nil)
        let patchedValue = try JSONValue.parse(Data(try XCTUnwrap(patched.stringValue).utf8))
        XCTAssertEqual(patchedValue["real"]?.boolValue, true)
        XCTAssertNil(patchedValue["mock"], "网页版 value 不含 mock 键；mock 标记在 NodeOutput 上（§3.2）")
        XCTAssertTrue(result.paramPatch.keys.contains("selectedCand"), "生成后重置选用")

        // 历史存档：生成一个运行目录，meta 记录需求。
        let dirs = try FileManager.default.contentsOfDirectory(atPath: rig.history.path)
        XCTAssertEqual(dirs.count, 1, "M1 存档应落盘一个运行目录")
        let meta = try JSONValue.parse(Data(contentsOf: rig.history.appendingPathComponent(dirs[0] + "/meta.json")))
        XCTAssertEqual(meta["brief"]?.stringValue, brief)
        XCTAssertEqual(meta["count"]?.doubleValue.map(Int.init), 3)
        XCTAssertEqual(meta["candidates"]?.arrayValue?.count, 2)
    }

    // MARK: - M2 精修（统一工作流走 mode 字段）

    func testRefineReplayUnified() async throws {
        let rig = try makeRig(unified: true)
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let brief = "2026 年会主视觉。"
        let instruction = "把标题改成「同行 2026」"
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": .string(brief)]),
            Self.node("m1", "M1"),
            Self.node("m2", "M2"),
            Self.node("b2", "io.brief", ["value": .string(instruction)]),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "m2", "image"),
            Self.edge("e3", "b2", "text", "m2", "instruction"),
        ])
        let first = await rig.runner.runNode("m1", document: document, context: rig.context)
        XCTAssertEqual(first.output.status, .done)
        // 统一工作流：M1 也带 mode。
        let generateCall = rig.transport.calls.last { $0.workflowId == "wf-canvas-1" && $0.operation == "run" && $0.input["mode"]?.stringValue == "generate" }
        XCTAssertEqual(generateCall?.input["mode"]?.stringValue, "generate")

        let second = await rig.runner.runNode("m2", document: document, context: rig.context)
        XCTAssertEqual(second.output.status, .done)
        XCTAssertTrue(second.output.mock)
        let refineCall = rig.transport.calls.last { $0.workflowId == "wf-canvas-1" && $0.operation == "run" && $0.input["mode"]?.stringValue == "refine" }
        XCTAssertEqual(refineCall?.input["mode"]?.stringValue, "refine")
        XCTAssertEqual(refineCall?.input["instruction"]?.stringValue, instruction)
        XCTAssertNotNil(refineCall?.input["image"]?.stringValue, "底图应解析为平台文件引用")

        let value = try XCTUnwrap(second.output.result)
        XCTAssertEqual(value["module"]?.stringValue, "M2")
        // prompt 取平台 outputs.prompt（server executeRefine 的解析），回放夹具未返回该字段。
        XCTAssertEqual(value["prompt"]?.stringValue, "")
        XCTAssertEqual(value["candidates"]?.arrayValue?.count, 1)
        XCTAssertNotNil(value["candidates"]?.arrayValue?.first?["provenance"], "精修候选必须补 provenance")
    }

    // MARK: - Prompt 创意

    func testCreativeReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("c1", "prompt.creative", ["brief": "原始需求", "designMode": "general"]),
        ], edges: [])
        let result = await rig.runner.runNode("c1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-cre-1")
        XCTAssertEqual(call?.input["brief"]?.stringValue, "原始需求")

        let object = try XCTUnwrap(result.paramPatch["creativeResult"]??.objectValue)
        XCTAssertEqual(object["m1_prompt"]?.stringValue, "整理后的 M1 提示词：年会主视觉，蓝金配色。")
        XCTAssertEqual(object["creative_directive"]?.stringValue, object["m1_prompt"]?.stringValue)
        XCTAssertNotNil(object["signature"]?.stringValue, "写回签名供缓存命中")
        let entries = try XCTUnwrap(result.paramPatch["creativeHistory"]??.arrayValue)
        XCTAssertEqual(entries.count, 1, "创意历史追加一条")
        XCTAssertEqual(result.output.result?.stringValue, object["m1_prompt"]?.stringValue)
    }

    // MARK: - 风格检索

    func testStyleReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": .string("年会主视觉需要气球与彩旗。")]),
            Self.node("s1", "io.style", ["mode": "auto", "limit": .number(3), "brief": ""]),
        ], edges: [Self.edge("e1", "b1", "text", "s1", "brief")])
        let result = await rig.runner.runNode("s1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-sty-1")
        XCTAssertEqual(call?.input["brief"]?.stringValue, "年会主视觉需要气球与彩旗。")
        XCTAssertEqual(call?.input["limit"]?.doubleValue.map(Int.init), 3)
        XCTAssertNotNil(call?.input["catalog_json"]?.stringValue, "元素检索带目录清单")

        let style = try XCTUnwrap(result.paramPatch["styleResult"]??.objectValue)
        XCTAssertEqual(style["elementIds"]?.arrayValue?.compactMap { $0.stringValue },
                       ["element_c43c55534f8bc1e7", "element_c9b69b54d11e8fdf"])
        XCTAssertEqual(style["revision"]?.stringValue, "15eb954fb4c5b20f")
        XCTAssertEqual(style["assets"]?.arrayValue?.count, 2)
        XCTAssertEqual(style["styleId"]?.stringValue, "sea-illustration")
    }

    // MARK: - 人物参考

    func testIllustrationReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("c1", "io.character", [
                "selectionMode": "single", "characterIds": .array([.string("robert")]),
                "randomCount": .number(1), "referenceMode": "sheet",
                "action": "Stand", "view": "Front", "brief": "",
            ]),
        ], edges: [])
        let result = await rig.runner.runNode("c1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-ill-1")
        XCTAssertEqual(call?.input["stage"]?.stringValue, "select")
        XCTAssertEqual(call?.input["selection_mode"]?.stringValue, "single")
        XCTAssertEqual(call?.input["character_ids"]?.arrayValue?.first?.stringValue, "robert")

        let reference = try XCTUnwrap(result.paramPatch["referenceResult"]??.objectValue)
        XCTAssertEqual(reference["assets"]?.arrayValue?.first?["id"]?.stringValue, "sheet_robert")
        XCTAssertEqual(reference["libraryRevision"]?.stringValue, "fc90da90c8c6")
        XCTAssertNotNil(reference["referenceContext"])
        XCTAssertNotNil(reference["signature"]?.stringValue)
    }

    // MARK: - 英文设计说明

    func testRationaleReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("r1", "design.rationale", [
                "image": .string(Self.dataURL), "context": .string("年会主视觉草案"),
            ]),
        ], edges: [])
        let result = await rig.runner.runNode("r1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-rat-1")
        XCTAssertEqual(call?.input["image"]?.stringValue, "upload-rat-1", "图片先上传再引用")
        XCTAssertEqual(call?.input["context"]?.stringValue, "年会主视觉草案")
        XCTAssertEqual(call?.input["origin_context"]?.stringValue, "", "上传图片模式 origin_context 为空")

        let rationale = try XCTUnwrap(result.paramPatch["rationaleResult"]??.objectValue)
        XCTAssertEqual(rationale["text"]?.stringValue,
                       "This KV pairs a deep blue stage with gold accents to celebrate the annual theme.")
        XCTAssertNotNil(rationale["signature"]?.stringValue)
    }

    // MARK: - 前景背景融合

    func testFusionReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("f1", "image.fusion", [
                "background": .string(Self.dataURL), "foreground": .string(Self.dataURL),
                "instruction": .string("自然融合"),
            ]),
        ], edges: [])
        let result = await rig.runner.runNode("f1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done, "融合结果记为完成")
        XCTAssertTrue(result.output.mock)
        XCTAssertEqual(result.output.notes, "前景背景融合完成，请复核主体与边缘。")
        XCTAssertEqual(rig.transport.calls.filter { $0.operation == "upload" }.count, 2, "背景与前景都先上传")
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-fus-1")
        XCTAssertEqual(call?.input["background"]?.stringValue, "upload-fus-1")
        XCTAssertEqual(call?.input["foreground"]?.stringValue, "upload-fus-1")
        XCTAssertEqual(call?.input["instruction"]?.stringValue, "自然融合")

        let value = try XCTUnwrap(result.output.result)
        XCTAssertEqual(value["real"]?.boolValue, true)
        XCTAssertNotNil(value["historyId"]?.stringValue, "融合结果必须存档")
        XCTAssertEqual(value["candidates"]?.arrayValue?.count, 1)
        let historyId = try XCTUnwrap(value["historyId"]?.stringValue)
        let meta = try JSONValue.parse(Data(contentsOf: rig.history
            .appendingPathComponent(historyId + "/meta.json")))
        XCTAssertEqual(meta["kind"]?.stringValue, "fusion")
    }

    // MARK: - 前景背景分离

    func testSeparationReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("s1", "image.separate", ["image": .string(Self.dataURL)]),
        ], edges: [])
        let result = await rig.runner.runNode("s1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        XCTAssertEqual(result.output.notes, "请检查前景的人物与文字；背景遮挡区域由 AI 补全。")
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-sep-1")
        XCTAssertEqual(call?.input["subjects"]?.stringValue, "主要主体、所有人物、标题文字")

        let value = try XCTUnwrap(result.output.result)
        XCTAssertEqual(value["module"]?.stringValue, "image.separate")
        XCTAssertEqual(value["titles"]?.arrayValue?.compactMap { $0.stringValue },
                       ["前景图（纯白底）", "补全背景"])
        let roles = value["candidates"]?.arrayValue?.compactMap { $0["role"]?.stringValue }
        XCTAssertEqual(roles, ["foreground", "background"])
        XCTAssertTrue(result.output.ports.isEmpty, "执行器只给信封值；端口切片在调度层（engine.js collectInputs）")
    }

    // MARK: - PNG 转 SVG

    func testVectorizeReplay() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("v1", "image.vectorize", ["image": .string(Self.dataURL)]),
        ], edges: [])
        let result = await rig.runner.runNode("v1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .done)
        XCTAssertTrue(result.output.mock)
        XCTAssertEqual(result.output.notes, "转换已完成，请放大复核五官、手指和文字。")
        let call = rig.transport.calls.last { $0.operation == "run" }
        XCTAssertEqual(call?.workflowId, "wf-vec-1")
        XCTAssertEqual(call?.input["image"]?.stringValue, "upload-vec-1")

        let value = try XCTUnwrap(result.output.result)
        let historyId = try XCTUnwrap(value["historyId"]?.stringValue)
        XCTAssertTrue(historyId.hasPrefix("vector-"))
        let dir = rig.history.appendingPathComponent(historyId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("vectorized.svg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("preview.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("source.png").path))
        let quality = try JSONValue.parse(Data(contentsOf: dir.appendingPathComponent("quality.json")))
        XCTAssertEqual(quality["score"]?.doubleValue.map(Int.init), 92)
        let regions = try JSONValue.parse(Data(contentsOf: dir.appendingPathComponent("regions.json")))
        XCTAssertEqual(regions["regions"]?.arrayValue?.count, 1)
        let candidate = try XCTUnwrap(value["candidates"]?.arrayValue?.first)
        XCTAssertNotNil(candidate["svgUrl"]?.stringValue)
        XCTAssertNotNil(candidate["reportUrl"]?.stringValue)
    }

    // MARK: - 错误路径（不伪造结果）

    func testMissingCredentialFailsHonestly() async throws {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let context = RunContext(projectId: "4076",
                                 historyDirectory: FileManager.default.temporaryDirectory,
                                 alpha: transport, credentials: InMemoryCredentialStore([:]))
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": .string("需求")]),
            Self.node("m1", "M1"),
        ], edges: [Self.edge("e1", "b1", "text", "m1", "brief")])
        let result = await runner.runNode("m1", document: document, context: context)
        XCTAssertEqual(result.output.status, .error)
        XCTAssertFalse(result.output.mock, "缺凭证是失败不是模拟")
        XCTAssertTrue((result.output.notes ?? "").contains("Alpha"), "应提示接入 Alpha：\(result.output.notes ?? "")")
        XCTAssertTrue(transport.calls.isEmpty, "缺凭证不得发起任何平台调用")
    }

    func testRefineWithoutBaseImage() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("m2", "M2", ["instruction": "改字"]),
        ], edges: [])
        let result = await rig.runner.runNode("m2", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .error)
        XCTAssertEqual(result.output.notes, "没有可用底图:连接参考图节点,或先真实试跑 M1 并在候选上点「选用」。")
    }

    func testFusionWithoutImages() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [Self.node("f1", "image.fusion")], edges: [])
        let result = await rig.runner.runNode("f1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .error)
        XCTAssertEqual(result.output.notes, "请选择背景图，或先运行连接到该端口的上游节点。")
    }

    func testVectorizeRejectsNonPNG() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        let document = GraphDocument(nodes: [
            Self.node("v1", "image.vectorize", ["image": .string("data:image/jpeg;base64,/9j/4AAQ")]),
        ], edges: [])
        let result = await rig.runner.runNode("v1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .error)
        XCTAssertEqual(result.output.notes, "请上传 PNG 原图，或连接已有图片。")
    }

    func testVectorizeRejectsBrokenPNG() async throws {
        let rig = try makeRig()
        defer { try? FileManager.default.removeItem(at: rig.history) }
        // data:image/png 前缀但字节不是 PNG 签名。
        let document = GraphDocument(nodes: [
            Self.node("v1", "image.vectorize", ["image": .string("data:image/png;base64,AAAA")]),
        ], edges: [])
        let result = await rig.runner.runNode("v1", document: document, context: rig.context)
        XCTAssertEqual(result.output.status, .error)
        XCTAssertEqual(result.output.notes, "请选择 PNG 原图；其他格式请先保存为 PNG。")
    }
}
