import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// PC05a 历史存档与 provenance 测试：runId 形状、meta 键与网页版一致、新旧互读、
/// tagRefined / resolveProvenance / candidateSource 行为（对照 server/index.js 与 shared/provenance.js）。
final class PC05aHistoryTests: XCTestCase {
    private var tempRoot: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pc05a-history-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"

    private func makeResult(workflowId: String = "wf-gen-1") -> GenerateExecutionResult {
        GenerateExecutionResult(
            workflowId: workflowId, titles: ["候选 1"],
            plan: .string("方向 A"),
            candidates: [.init(id: "plat-cand-1", mime: "image/png", name: "cand-1.png", size: 132,
                               provenance: nil, firstPrompt: "提示词一")],
            elapsedMs: 8200, usage: .object(["tokens": .number(120)]), requestId: "req-1", mock: true)
    }

    // MARK: - runId 形状（index.js archiveRun / archiveSeparation）

    func testMakeRunIdShapes() throws {
        let date = Date(timeIntervalSince1970: 1_780_000_000)  // 固定时间
        let truncated = HistoryArchive.makeRunId(truncated: true, date: date, random: { 0.5 })
        XCTAssertTrue(truncated.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}-[0-9a-z]{4}$"#, options: .regularExpression) != nil,
                      "M1/M2：19 位时间戳 + 4 位随机：\(truncated)")
        let full = HistoryArchive.makeRunId(truncated: false, date: date, random: { 0.5 })
        XCTAssertTrue(full.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}-\d{3}Z-[0-9a-z]{6}$"#, options: .regularExpression) != nil,
                      "分离/融合：完整时间戳 + 6 位随机：\(full)")
    }

    // MARK: - archiveGenerate 的 meta 与 index.js archiveRun 同键

    func testArchiveGenerateMetaMatchesWebKeys() async throws {
        let root = tempRoot
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = MockAlphaTransport(fixtures: [
            "wf-gen-1": ["files": .object(["plat-cand-1": .object(["mime": "image/png", "base64": .string(Self.pngBase64)])])],
        ])
        let context = RunContext(projectId: "4076", historyDirectory: root,
                                 alpha: transport, credentials: InMemoryCredentialStore([:]))
        let meta = try await HistoryArchive.archiveGenerate(
            brief: "年会主视觉", count: 3,
            refImages: [ImageBytes(data: Data(), mime: "image/png", name: "ref.png")],
            result: makeResult(), style: nil, context: context,
            credential: ResolvedRole(workflowId: "wf-gen-1", credential: .token("tok"), unified: false))
        // 与 index.js archiveRun 的 meta 键一一对应。
        XCTAssertEqual(Set(meta.objectValue?.keys.map { $0 } ?? []),
                       ["id", "at", "projectId", "workflowId", "brief", "count", "style", "plan",
                        "titles", "candidates", "refs", "elapsedMs", "usage", "requestId"])
        let id = try XCTUnwrap(meta["id"]?.stringValue)
        let candidate = try XCTUnwrap(meta["candidates"]?.arrayValue?.first)
        XCTAssertEqual(candidate["file"]?.stringValue, "cand-1.png")
        XCTAssertEqual(candidate["title"]?.stringValue, "候选 1")
        XCTAssertEqual(candidate["firstPrompt"]?.stringValue, "提示词一")
        // 候选落盘 + refs 落盘。
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(id + "/cand-1.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(id + "/ref-1.png").path))
        // 源 `provenance: c.provenance`：执行器未设置时键不落地（由 itemToJSON 读取时按存档需求补）。
        XCTAssertNil(candidate["provenance"])
        let item = HistoryArchive.itemToJSON(meta, historyRoot: root)
        let provenance = try XCTUnwrap(item["candidates"]?.arrayValue?.first?["provenance"])
        XCTAssertEqual(provenance["origins"]?.arrayValue?.first?["brief"]?.stringValue, "年会主视觉")
        XCTAssertEqual(provenance["origins"]?.arrayValue?.first?["role"]?.stringValue, "original")
        XCTAssertEqual(provenance["changes"]?.arrayValue?.count, 0)
    }

    // MARK: - 新旧互读：网页版 meta 形状 → 原生 itemToJSON

    func testReadWebShapedMeta() throws {
        let root = tempRoot
        defer { try? FileManager.default.removeItem(at: root) }
        // 手写一份 index.js archiveRun 产出的 meta（含历史目录里的文件）。
        let runId = "2026-12-08T16-00-00-ab12"
        let dir = root.appendingPathComponent(runId, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.pngBase64.utf8).write(to: dir.appendingPathComponent("cand-1.png"))
        let webMeta: JSONValue = .object([
            "id": .string(runId),
            "at": "2026-12-08T16:00:00.123Z",
            "projectId": "4076",
            "workflowId": "27565",
            "brief": "网页版存档的需求",
            "count": .number(3),
            "style": .null,
            "plan": .string("方向 A"),
            "titles": .array([.string("候选 1")]),
            "candidates": .array([.object([
                "id": "plat-1", "file": "cand-1.png", "mime": "image/png", "size": .number(132),
                "firstPrompt": "提示词一", "title": "候选 1",
            ])]),
            "refs": .array([.object(["file": "ref-1.png", "mime": "image/png"])]),
            "elapsedMs": .number(8200),
            "usage": .null,
            "requestId": "req-web-1",
        ])
        let metaData = try JSONEncoder().encode(webMeta)
        try metaData.write(to: dir.appendingPathComponent("meta.json"))

        let read = try XCTUnwrap(HistoryArchive.readMeta(historyId: runId, in: root))
        XCTAssertEqual(read["brief"]?.stringValue, "网页版存档的需求")
        let item = HistoryArchive.itemToJSON(read, historyRoot: root)
        // {...meta}：plan 等键全部保留。
        XCTAssertEqual(item["plan"]?.stringValue, "方向 A")
        XCTAssertEqual(item["brief"]?.stringValue, "网页版存档的需求")
        let candidate = try XCTUnwrap(item["candidates"]?.arrayValue?.first)
        XCTAssertEqual(candidate["url"]?.stringValue, "/api/history/" + runId + "/cand-1.png")
        XCTAssertEqual(candidate["historyId"]?.stringValue, runId)
        XCTAssertEqual(candidate["workflowId"]?.stringValue, "27565")
        // meta 没带 provenance：按存档需求补 originSnapshot。
        let provenance = try XCTUnwrap(candidate["provenance"])
        XCTAssertEqual(provenance["origins"]?.arrayValue?.first?["brief"]?.stringValue, "网页版存档的需求")
        let ref = try XCTUnwrap(item["refs"]?.arrayValue?.first)
        XCTAssertEqual(ref["url"]?.stringValue, "/api/history/" + runId + "/ref-1.png")
        // list 也能列出它。
        XCTAssertEqual(HistoryArchive.list(in: root).count, 1)
    }

    // MARK: - tagRefined / resolveProvenance

    func testTagRefinedAppendsChange() async throws {
        let root = tempRoot
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = MockAlphaTransport(fixtures: [
            "wf-gen-1": ["files": .object(["plat-cand-1": .object(["mime": "image/png", "base64": .string(Self.pngBase64)])])],
        ])
        let context = RunContext(projectId: "4076", historyDirectory: root,
                                 alpha: transport, credentials: InMemoryCredentialStore([:]))
        let meta = try await HistoryArchive.archiveGenerate(
            brief: "年会主视觉", count: 1, refImages: [], result: makeResult(), style: nil, context: context,
            credential: ResolvedRole(workflowId: "wf-gen-1", credential: .token("tok"), unified: false))
        let archivedCandidate = try XCTUnwrap(meta["candidates"]?.arrayValue?.first)
        let source: JSONValue = .object([
            "kind": "file", "historyId": meta["id"] ?? .null,
            "file": archivedCandidate["file"] ?? .null,
        ])
        let tagged = HistoryArchive.tagRefined(
            [.object(["id": "plat-m2-1", "file": "cand-1.png", "mime": "image/png"])],
            source: source, instruction: "改标题", newBrief: nil, prompt: "", historyRoot: root)
        let provenance = try XCTUnwrap(tagged.first?["provenance"])
        // inherit：保留 origins，追加 refine change。
        XCTAssertEqual(provenance["origins"]?.arrayValue?.first?["brief"]?.stringValue, "年会主视觉")
        let changes = try XCTUnwrap(provenance["changes"]?.arrayValue)
        XCTAssertEqual(changes.last?["kind"]?.stringValue, "refine")
        XCTAssertEqual(changes.last?["instruction"]?.stringValue, "改标题")
    }

    func testResolveProvenanceByHistoryAndFileId() async throws {
        let root = tempRoot
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = MockAlphaTransport(fixtures: [
            "wf-gen-1": ["files": .object(["plat-cand-1": .object(["mime": "image/png", "base64": .string(Self.pngBase64)])])],
        ])
        let context = RunContext(projectId: "4076", historyDirectory: root,
                                 alpha: transport, credentials: InMemoryCredentialStore([:]))
        let meta = try await HistoryArchive.archiveGenerate(
            brief: "按 fileId 反查", count: 1, refImages: [], result: makeResult(), style: nil, context: context,
            credential: ResolvedRole(workflowId: "wf-gen-1", credential: .token("tok"), unified: false))
        let id = try XCTUnwrap(meta["id"]?.stringValue)
        // 按 historyId + file。
        let byHistory = HistoryArchive.resolveProvenance(
            .object(["historyId": .string(id), "file": "cand-1.png"]), historyRoot: root)
        XCTAssertEqual(byHistory["origins"]?.arrayValue?.first?["brief"]?.stringValue, "按 fileId 反查")
        // 按 fileId（候选的平台 id）反查整库。
        let byFileId = HistoryArchive.resolveProvenance(
            .object(["fileId": .string("plat-cand-1")]), historyRoot: root)
        XCTAssertEqual(byFileId["origins"]?.arrayValue?.first?["brief"]?.stringValue, "按 fileId 反查")
        // 查不到：empty provenance。
        let missing = HistoryArchive.resolveProvenance(
            .object(["historyId": .string("nope"), "file": "x.png"]), historyRoot: root)
        XCTAssertEqual(missing["origins"]?.arrayValue?.count, 0)
    }

    // MARK: - candidateSource（realRun.js）

    func testCandidateSourcePrefersHistoryReference() throws {
        let fromUrl = RunnerInputs.candidateSource(.object([
            "url": .string("/api/history/2026-12-08T16-00-00-ab12/cand-1.png"),
        ]))
        XCTAssertEqual(fromUrl["kind"]?.stringValue, "file")
        XCTAssertEqual(fromUrl["historyId"]?.stringValue, "2026-12-08T16-00-00-ab12")
        XCTAssertEqual(fromUrl["file"]?.stringValue, "cand-1.png")
        XCTAssertEqual(fromUrl["fileId"]?.stringValue, "", "历史引用没有平台 id 时是空串（candidate.id || ''）")

        // fileId 取候选的 id（平台文件 id），未设置时为空串（与 assetReferences.js 一致）。
        let fromIds = RunnerInputs.candidateSource(.object([
            "id": "plat-9", "workflowId": "wf-gen-1",
        ]))
        XCTAssertEqual(fromIds["fileId"]?.stringValue, "plat-9")
        XCTAssertEqual(fromIds["workflowId"]?.stringValue, "wf-gen-1")
    }
}
