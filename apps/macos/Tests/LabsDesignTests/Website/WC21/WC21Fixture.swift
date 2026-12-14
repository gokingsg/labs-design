import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
struct WC21Fixture {
    static let sourceID = "src_00000001"
    nonisolated static let modelName = "test/pi"
    nonisolated static let resultTitle = "城市设计展：在街区中看见设计"
    let model: WebsiteCanvasModel
    let runner = Runner()
    let session = WebsiteAgentSession()

    init(connected: Bool = true, writable: Bool = true) throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("wc21-\(UUID().uuidString)", isDirectory: true)
        let folder = try ProjectFolder.create(at: temp, name: "城市设计展（测试示例）")
        let record = WebsiteSourceRecord(id: Self.sourceID, url: "https://example.com/design", finalURL: "https://example.com/design",
                                         title: "城市设计展参考页", capturedAt: .distantPast, status: .complete,
                                         counts: .init(texts: 1, icons: 0, images: 0, colors: 0))
        let kit = WebsiteSourceKit(texts: [SourceText(id: "txt_1", role: .heading, level: 1, text: "城市设计展")])
        UserDefaults.standard.removeObject(forKey: WebsiteCanvasModel.agentModelKey)
        model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { NoRender() }, exporter: NoRender(),
                                   ids: .sequential(), sources: SourceStore(source: .init(record: record, kit: kit, folder: temp)),
                                   agentPlanner: connected ? Planner() : nil, agentRunner: connected ? runner : nil)
        model.open(.init(id: folder.manifest.id, name: folder.manifest.name, root: temp, style: nil, writable: writable))
    }

    func clean() {
        guard let root = model.project?.root else { return }
        model.close()
        try? FileManager.default.removeItem(at: root)
    }

    private struct NoRender: WebsitePipelining, WebsiteExporting {
        func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                      progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
            throw WebsiteError("未调用")
        }
        nonisolated func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
            throw WebsiteError("未调用")
        }
    }

    private struct SourceStore: WebsiteSourceStoring {
        let source: WebsiteSource
        func list(_ project: WebsiteProject) throws -> [WebsiteSource] { [source] }
        func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
                  _ project: WebsiteProject) throws -> WebsiteSource { throw WebsiteError("未调用") }
        func delete(_ sourceID: String, _ project: WebsiteProject) throws { throw WebsiteError("未调用") }
    }

    struct Input: Codable, Equatable {
        let task: String
        let brief: String?
        let blocks: [String]?
        let instructions: String
        let source: String?
    }

    private struct Planner: WebsiteAgentPlanning {
        func prompt(for request: WebsiteAgentRequest) throws -> WebsiteAgentPrompt {
            let input: Input = switch request.task {
            case .generate(let brief): .init(task: "generate", brief: brief, blocks: nil,
                                            instructions: request.instructions, source: request.source?.id)
            case .fill(let blocks): .init(task: "fill", brief: nil, blocks: blocks,
                                         instructions: request.instructions, source: request.source?.id)
            }
            return .init(system: "测试替身", user: String(decoding: try JSONEncoder().encode(input), as: UTF8.self),
                         notes: ["测试示例：来自替身规划器与运行器，未调用 Pi。"])
        }

        func parse(_ text: String, model: String, prompt: WebsiteAgentPrompt, request: WebsiteAgentRequest,
                   ids: inout WebsiteIDGenerator) throws -> WebsiteAgentResult {
            switch request.task {
            case .generate:
                var hero = BlockPresets.makeBlock("hero-split", ids: &ids)!
                hero.name = "展览首屏"
                hero.elements[1].text = text
                let info = BlockPresets.makeBlock("text", ids: &ids)!
                return .init(task: request.task, blocks: [hero, info], notes: prompt.notes, model: model)
            case .fill(let target):
                var blocks = request.draft.blocks
                var changes: [WebsiteAgentChange] = []
                for i in blocks.indices where target.isEmpty || target.contains(blocks[i].id) {
                    for j in blocks[i].elements.indices {
                        let element = blocks[i].elements[j]
                        guard element.kind == .heading || element.kind == .text else { continue }
                        let after = element.kind == .heading ? "走进街区，发现公共设计" :
                            "从城市日常出发，了解街区里的公共设计。沿着展览动线，可以看到街道设施、社区标识和公共空间如何回应居民的日常需要。参观时不妨带上一个问题：什么样的设计能让更多人自在地使用同一处空间？"
                        guard after != element.text else { continue }
                        changes.append(.init(block: blocks[i].id, element: element.id, field: "text", before: element.text, after: after))
                        blocks[i].elements[j].text = after
                    }
                }
                return .init(task: request.task, blocks: blocks, changes: changes, notes: prompt.notes, model: model)
            }
        }
    }

    actor Runner: WebsiteAgentRunning {
        struct Call: Equatable {
            let input: Input
            let model: String?
            let timeout: Duration
        }
        enum Outcome { case success, paused, waitForCancellation, failure(WebsiteAgentError) }
        private(set) var calls: [Call] = []
        private(set) var cancellations = 0
        private var outcome: Outcome = .success

        private var pending: CheckedContinuation<Void, Never>?
        func finishPausedRequest() {
            pending?.resume()
            pending = nil
        }

        func setOutcome(_ outcome: Outcome) { self.outcome = outcome }

        func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply {
            calls.append(.init(input: try JSONDecoder().decode(Input.self, from: Data(prompt.user.utf8)), model: model, timeout: timeout))
            switch outcome {
            case .success: break
            case .paused:
                await withCheckedContinuation { pending = $0 }
            case .failure(let error): throw error
            case .waitForCancellation:
                do { try await Task.sleep(for: .seconds(10)) }
                catch { cancellations += 1; throw error }
            }
            return .init(text: WC21Fixture.resultTitle, model: WC21Fixture.modelName)
        }
    }

    func waitForCalls(_ count: Int) async throws {
        for _ in 0..<200 {
            if await runner.calls.count >= count { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw WebsiteError("测试运行器未收到预期的请求")
    }
}
