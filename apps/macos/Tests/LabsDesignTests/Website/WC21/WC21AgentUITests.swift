import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
final class WC21AgentUITests: XCTestCase {
    func testLateCancellationAfterReopeningSameProject() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let model = fixture.model
        let project = try XCTUnwrap(model.project)
        await fixture.runner.setOutcome(.paused)
        let first = Task { await model.askAgent(.generate(brief: "旧请求")) }
        try await fixture.waitForCalls(1)
        model.close()
        model.open(project)
        await fixture.runner.setOutcome(.waitForCancellation)
        let second = Task { await model.askAgent(.generate(brief: "新请求")) }
        try await fixture.waitForCalls(2)
        await fixture.runner.finishPausedRequest()
        _ = await first.value
        XCTAssertEqual(model.agentState, .running(.generate(brief: "新请求")))
        model.cancelAgent()
        _ = await second.value
        XCTAssertEqual(model.agentState, .idle)
        XCTAssertNil(model.agentSuggestion)
        let cancellations = await fixture.runner.cancellations
        XCTAssertEqual(cancellations, 1)
    }

    func testEntriesAndPreselectedSource() throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        let source: WebsiteAgentEntry = .reference(WC21Fixture.sourceID)
        let entries: [WebsiteAgentEntry] = [.start, .wireframe, .content, source]
        for (connected, writable, reason) in [(false, true, "AI 助手未接入"), (true, false, "当前项目为只读。")] {
            let disabled = try WC21Fixture(connected: connected, writable: writable)
            defer { disabled.clean() }
            for entry in entries {
                XCTAssertEqual(WebsiteAgentSession.entryUnavailable(entry, in: disabled.model), reason)
                XCTAssertFalse(disabled.session.open(entry, in: disabled.model))
            }
        }
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))
        XCTAssertFalse(session.open(.content, in: model))
        XCTAssertTrue(session.open(.start, in: model))
        XCTAssertTrue(session.allowsCapture)
        XCTAssertTrue(session.open(source, in: model))
        XCTAssertEqual(session.mode, .generate)
        XCTAssertEqual(session.sourceID, WC21Fixture.sourceID)
        XCTAssertFalse(session.allowsCapture)
        XCTAssertFalse(session.open(.reference("missing"), in: model))
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 0)))
        XCTAssertFalse(WebsiteStartView.isVisible(for: model))
        XCTAssertTrue(session.open(.wireframe, in: model))
        XCTAssertEqual(session.mode, .generate)
        model.stage = .content
        XCTAssertTrue(session.open(.content, in: model))
        XCTAssertEqual(session.mode, .fill)
        XCTAssertNil(session.sourceID)
        XCTAssertTrue(session.open(source, in: model))
        XCTAssertEqual(session.mode, .fill)
        XCTAssertEqual(session.sourceID, WC21Fixture.sourceID)
        XCTAssertEqual(session.scope, .all)
    }

    func testGenerateFormAppliesAndUndoesOnce() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        XCTAssertTrue(session.open(.start, in: model))
        for brief in [" \n ", String(repeating: "字", count: WebsiteAgentLimits.brief + 1)] {
            session.brief = brief
            XCTAssertNil(session.submission(in: model))
        }
        session.brief = " 城市展览网站\n "
        session.instructions = " 语气克制\n "
        session.sourceID = WC21Fixture.sourceID
        model.agentModel = "模型?"
        XCTAssertNil(session.submission(in: model))
        model.agentModel = " vendor/model:version-1 "
        await session.submit(in: model)
        let calls = await fixture.runner.calls
        XCTAssertEqual(calls, [.init(input: .init(task: "generate", brief: "城市展览网站", blocks: nil,
                                                  instructions: "语气克制", source: WC21Fixture.sourceID),
                                      model: "vendor/model:version-1", timeout: .seconds(180))])
        let preview = try XCTUnwrap(model.agentSuggestion)
        XCTAssertEqual(preview.model, WC21Fixture.modelName)
        let hero = try XCTUnwrap(preview.blocks.first)
        let image = try XCTUnwrap(hero.elements.first { $0.kind == .image })
        XCTAssertEqual(WebsiteAgentPreview.imageCount(in: hero, pending: [:]), 0)
        XCTAssertEqual(WebsiteAgentPreview.imageCount(in: hero, pending: ["\(hero.id)/\(image.id)": "img_1"]), 1)
        XCTAssertTrue(model.draft.blocks.isEmpty)
        XCTAssertTrue(session.adopt(in: model))
        XCTAssertFalse(session.isPresented)
        XCTAssertEqual(model.stage, .wireframe)
        XCTAssertEqual(model.draft.blocks, preview.blocks)
        XCTAssertNil(model.agentSuggestion)
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)
    }

    func testFillScopesAndRepeatUsesOriginalParametersAfterSelectionChanges() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        XCTAssertTrue(model.apply(.insertBlock(preset: "hero-split", at: 0)))
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 1)))
        let blocks = model.draft.blocks
        model.stage = .content
        XCTAssertTrue(session.open(.reference(WC21Fixture.sourceID), in: model))
        XCTAssertEqual(session.submission(in: model)?.task, .fill(blocks: []))
        session.scope = .selected
        model.selection = .init()
        XCTAssertNil(session.submission(in: model))
        model.selection = .init(block: blocks[1].id)
        session.instructions = "突出展览主题"
        await session.submit(in: model)
        let preview = try XCTUnwrap(model.agentSuggestion)
        XCTAssertEqual(Set(preview.changes.map(\.block)), [blocks[1].id])
        XCTAssertEqual(preview.blocks[0], blocks[0])
        XCTAssertEqual(model.draft.blocks, blocks)
        XCTAssertEqual(WebsiteAgentPreview.fieldLabel(try XCTUnwrap(preview.changes.first), in: preview.blocks[1]), "第 1 个元素 · 标题 · 文字")

        model.selection = .init(block: blocks[0].id)
        session.sourceID = nil
        session.instructions = "尚未提交的新要求"
        model.agentModel = "another/model"
        await session.repeatRequest(in: model)
        let calls = await fixture.runner.calls
        XCTAssertEqual(calls.count, 2)
        // 重新生成沿用原任务、补充要求与来源；模型用当前所选（WC22：默认模型失效时可改选后重试）。
        XCTAssertEqual(calls.first?.input, calls.last?.input)
        XCTAssertEqual(calls.first, .init(input: .init(task: "fill", brief: nil, blocks: [blocks[1].id],
                                                       instructions: "突出展览主题", source: WC21Fixture.sourceID),
                                           model: nil, timeout: .seconds(120)))
        XCTAssertEqual(calls.last?.model, "another/model")
        session.discard(in: model)
        XCTAssertNil(model.agentSuggestion)
        XCTAssertEqual(model.draft.blocks, blocks)

        session.scope = .all
        await session.submit(in: model)
        let allCalls = await fixture.runner.calls
        XCTAssertEqual(allCalls.last?.input.blocks, [])
        XCTAssertTrue(session.adopt(in: model))
        XCTAssertEqual(model.stage, .content)
        XCTAssertEqual(model.draft.blocks.map(\.id), blocks.map(\.id))
        model.undo()
        XCTAssertEqual(model.draft.blocks, blocks)
    }

    func testRunningLocksRequestsButNotEditingAndCanCancelAfterReopening() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        await fixture.runner.setOutcome(.waitForCancellation)
        XCTAssertTrue(session.open(.start, in: model))
        session.brief = "展览官网"
        let running = Task { await session.submit(in: model) }
        defer { session.cancel(in: model) }
        try await fixture.waitForCalls(1)
        XCTAssertEqual(model.agentState, .running(.generate(brief: "展览官网")))
        XCTAssertNotNil(session.startedAt)
        XCTAssertNil(session.submission(in: model))
        XCTAssertFalse(session.canRepeat(in: model))
        XCTAssertFalse(session.open(.wireframe, in: model))
        await session.submit(in: model)
        await session.repeatRequest(in: model)
        let calls = await fixture.runner.calls
        XCTAssertEqual(calls.count, 1)
        session.hide()
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 0)))
        XCTAssertFalse(WebsiteStartView.isVisible(for: model))
        session.resume(in: model)
        XCTAssertTrue(session.isPresented)
        session.cancel(in: model)
        await running.value
        let cancellations = await fixture.runner.cancellations
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(model.agentState, .idle)
        XCTAssertNil(session.startedAt)
        XCTAssertNil(model.agentSuggestion)
        XCTAssertNotNil(session.submission(in: model))
    }

    func testProjectChangeClosesOldFormAndWaitsForCancellation() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        await fixture.runner.setOutcome(.waitForCancellation)
        XCTAssertTrue(session.open(.start, in: model))
        session.brief = "旧项目的简述"
        let running = Task { await session.submit(in: model) }
        defer { session.cancel(in: model) }
        try await fixture.waitForCalls(1)

        var next = try XCTUnwrap(model.project)
        next.name = "重新打开的网站"
        model.open(next)
        session.resetPresentation()
        XCTAssertFalse(session.isPresented)
        XCTAssertFalse(session.open(.start, in: model))
        await running.value
        XCTAssertTrue(session.open(.start, in: model))
        XCTAssertTrue(session.brief.isEmpty)
        XCTAssertNil(model.agentSuggestion)
    }

    func testFailureGuidanceAndRetryThenProtectsNewEditsInFillPreview() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        let reason = "没有找到本机 Pi。"
        await fixture.runner.setOutcome(.failure(.init(.notInstalled, reason)))
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 0)))
        model.stage = .content
        XCTAssertTrue(session.open(.content, in: model))
        await session.submit(in: model)
        XCTAssertEqual(model.agentState, .failed(reason))
        XCTAssertEqual(WebsiteAgentSession.failureGuidance(for: reason), "请在终端安装并登录 pi 后重试")
        XCTAssertNotNil(WebsiteAgentSession.failureGuidance(for: "Pi 尚无可用模型或登录已失效。"))
        XCTAssertNil(WebsiteAgentSession.failureGuidance(for: "找不到这个参考网页。"))
        XCTAssertNil(WebsiteAgentSession.failureGuidance(for: "Pi 生成超时。"))
        XCTAssertTrue(session.canRepeat(in: model))

        await fixture.runner.setOutcome(.success)
        await session.repeatRequest(in: model)
        XCTAssertEqual(model.agentState, .idle)
        XCTAssertNotNil(model.agentSuggestion)
        XCTAssertFalse(session.open(.content, in: model), "不能用新请求跳过未处理的预览")
        XCTAssertTrue(model.apply(.renameBlock(model.draft.blocks[0].id, name: "编辑后的区块")))
        XCTAssertNotNil(session.adoptionUnavailable(in: model))
        XCTAssertFalse(session.adopt(in: model))
        XCTAssertEqual(model.draft.blocks[0].name, "编辑后的区块")
        await session.repeatRequest(in: model)
        XCTAssertNil(session.adoptionUnavailable(in: model))
        XCTAssertTrue(session.adopt(in: model))
        XCTAssertEqual(model.draft.blocks[0].name, "编辑后的区块")
    }
}
