import AppKit
import ImageIO
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import WebKit
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasBodyPC07bTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
    private let tinyPNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+nmQAAAABJRU5ErkJggg=="

    private func scratch() throws -> URL {
        let folder = root.appendingPathComponent("apps/macos/.build/pc07b-tmp/test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func model(at folder: URL, fixture: String, roles: [String: String]) throws -> (CanvasPageModel, MockAlphaTransport) {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/\(fixture)"))
        let credential = InMemoryCredentialStore(Dictionary(uniqueKeysWithValues: roles.map {
            (InMemoryCredentialStore.key(role: $0.key, project: "4076"), (workflowId: $0.value, credential: AlphaCredential.token("test")))
        }))
        let env = CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: folder.appendingPathComponent("history"),
                                       liveTransport: { transport }, credentials: { credential }, executors: StandardExecutors.all)
        return (CanvasPageModel(environment: env, dataDirectory: folder), transport)
    }

    private func body(_ model: CanvasPageModel, _ node: GraphNode) throws -> CanvasNodeBody {
        .init(model: model, id: node.id, definition: try XCTUnwrap(NodeCatalog.standard.definition(node.data.defId)))
    }

    private func awaitRun(_ body: CanvasNodeBody) async throws -> NodeOutput {
        body.generateOrCancel()
        XCTAssertTrue(body.running, "应从节点体进入现有运行入口")
        for _ in 0..<350 where body.running { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(body.running)
        let output = try XCTUnwrap(body.output)
        XCTAssertTrue(output.mock, output.notes ?? "回放必须标记模拟")
        XCTAssertEqual(CanvasBodyResult.badge(output), "模拟")
        return output
    }

    func testBrandPresentationUsesSecondChoiceAndOnlyMountsPNG() async throws {
        let folder = try scratch()
        let (model, transport) = try model(at: folder, fixture: "presentation", roles: ["slideStyle": "pc05b-style", "deck": "pc05b-deck"])
        model.insertTemplate(try XCTUnwrap(GraphTemplates.template("labs-presentation")))
        let brief = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "io.brief" })
        let style = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "design.slideStyle" })
        let deck = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "design.presentation" })
        model.updateParams(brief.id, patch: ["value": "品牌开放日演示"])
        model.updateParams(deck.id, patch: ["pageCount": 2])
        let styleBody = try body(model, style)
        let deckBody = try body(model, deck)
        XCTAssertFalse(CanvasBodyPresentation.canRun(deckBody))
        let styled = try await awaitRun(styleBody)
        let choices = try XCTUnwrap(styled.result?["candidates"]?.arrayValue?.filter { $0["ok"] == true })
        XCTAssertGreaterThanOrEqual(choices.count, 2)
        let direction = try XCTUnwrap(choices.dropFirst().first?["id"])
        let previous = styleBody.params
        XCTAssertTrue(CanvasBodyPresentation.choose(direction, id: style.id, model: model))
        XCTAssertEqual(styleBody.params["selectedDirection"], direction)
        let saved = try XCTUnwrap(styleBody.params["value"])
        XCTAssertEqual(saved["direction"], direction)
        XCTAssertEqual(saved["mock"], true)
        let edited = try XCTUnwrap(styleBody.node)
        XCTAssertNil(RunnerInputs.synthesize(node: edited, registry: NodeCatalog.standard,
                     context: RunContext(projectId: "4076", historyDirectory: folder, alpha: transport), nodes: [:], edges: []),
                     "重开草稿后，不能把带模拟标记的旧方案通过真实结果回退传给下游")
        model.undo(); XCTAssertEqual(styleBody.params, previous)
        model.redo(); XCTAssertEqual(styleBody.params["selectedDirection"], direction)
        XCTAssertTrue(CanvasBodyPresentation.canRun(deckBody))
        let built = try await awaitRun(deckBody)
        XCTAssertEqual(built.status, .review, built.notes ?? "")
        let call = try XCTUnwrap(transport.calls.last { $0.workflowId == "pc05b-deck" })
        XCTAssertEqual(call.input["style_name"], choices[1]["spec"]?["name"])
        XCTAssertNotEqual(call.input["style_name"], choices[0]["spec"]?["name"])
        XCTAssertEqual(built.result?["style"]?["direction"], direction)
        let pages = try XCTUnwrap(built.result?["pages"]?.arrayValue)
        XCTAssertEqual(pages.count, 2)
        let history = model.runs.environment.historyDirectory
        let ruleStore = folder.appendingPathComponent("rules", isDirectory: true)
        try FileManager.default.createDirectory(at: ruleStore, withIntermediateDirectories: true)
        let cache = CanvasBodySlideCache(ruleStoreDirectory: ruleStore)
        let reference = try XCTUnwrap(pages.first?["url"]?.stringValue)
        let png = try await cache.snapshot(reference, history: history)
        let expectedFolder = try XCTUnwrap(CanvasBodyArchiveFile.reference(reference, history: history)).deletingLastPathComponent()
        XCTAssertEqual(png.deletingLastPathComponent().path, expectedFolder.path)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: png)))
        XCTAssertEqual(bitmap.pixelsWide, 960); XCTAssertEqual(bitmap.pixelsHigh, 540)
        XCTAssertEqual(png.pathExtension, "png")
        let attributes = try FileManager.default.attributesOfItem(atPath: png.path)
        let hit = try await cache.snapshot(reference, history: history)
        XCTAssertEqual(hit, png)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: hit.path)[.modificationDate] as? Date, attributes[.modificationDate] as? Date)
        for page in pages.dropFirst() { _ = try await cache.snapshot(try XCTUnwrap(page["url"]?.stringValue), history: history) }
        for choice in choices {
            let keyPages = try XCTUnwrap(choice["pages"]?.arrayValue)
            for page in choice["id"] == direction ? keyPages : Array(keyPages.prefix(1)) {
                _ = try await cache.snapshot(try XCTUnwrap(page["url"]?.stringValue), history: history)
            }
        }
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.frame = CGRect(x: 0, y: 0, width: 1500, height: 900)
        model.attach(canvas)
        XCTAssertFalse(hasWebView(canvas))
        for (node, filename) in [(style, "01-样式方案"), (deck, "02-演示页缩略图")] {
            let def = try XCTUnwrap(NodeCatalog.standard.definition(node.data.defId))
            let measured = try XCTUnwrap(model.bodyHeights.heights(for: model, inset: canvas.theme.contentInset)[node.id])
            XCTAssertGreaterThan(measured, CanvasNodeBody.compactThreshold)
            XCTAssertLessThan(measured, CanvasBodyHeights.limit)
            XCTAssertNil(model.document.nodes.first { $0.id == node.id }?.height)
            let inset = canvas.theme.contentInset
            try await capture(CanvasNodeBody(model: model, id: node.id, definition: def).environment(\.canvasBodySlideCache, cache),
                              width: def.defaultWidth - 2 * inset, height: measured + Labs.radiusM, name: filename)
        }
        let preview = CanvasBodyDeckPreview(selection: .init(title: "品牌开放日演示", pages: pages, index: 0, mock: built.mock,
                                            deckRef: built.result?["deckUrl"]?.stringValue), history: history, cache: cache)
        try await capture(preview, width: Labs.sheetWidth, height: Labs.settingsHeight, name: "03-放大视图")
        let deckParts = try XCTUnwrap(CanvasBodyArchiveFile.parts(built.result?["deckUrl"]?.stringValue))
        let deckExport = try CanvasBodyExport(history: history, id: deckParts.id, filename: deckParts.name, kind: .deck)
        XCTAssertEqual(deckExport.name, "deck.html")
        let dest = folder.appendingPathComponent(deckExport.name)
        try deckExport.copy(to: dest)
        XCTAssertEqual(try Data(contentsOf: dest), try Data(contentsOf: XCTUnwrap(CanvasBodyArchiveFile.reference(built.result?["deckUrl"]?.stringValue, history: history))))
        let listing = CanvasBodyHistoryArchive.read(history, knownMock: CanvasBodyHistoryArchive.mockIndex(model.sessions.jobs.records))
        XCTAssertEqual(Set(listing.entries.map(\.kind)), ["slideStyle", "deck"])
        XCTAssertTrue(listing.entries.allSatisfy { $0.mock == true && $0.problems.isEmpty && !$0.canRestore })
    }

    func testPresentationBodyFactoryMountAndZoomGate() throws {
        let (model, _) = try model(at: scratch(), fixture: "presentation", roles: [:])
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        view.frame = CGRect(x: 0, y: 0, width: 1500, height: 800)
        model.attach(view)
        let nodes = CanvasBodyPresentation.kinds.sorted().enumerated().map { index, definition in
            NodeCatalog.makeNode(definitionID: definition, position: CGPoint(x: Double(index) * 420 + 20, y: 20))
        }
        XCTAssertTrue(model.apply(.addNodes(nodes)))
        func mounted(_ root: NSView) -> [String] {
            if let host = root as? CanvasNodeBodyHost { return [host.rootView.content.id] }
            return root.subviews.flatMap { mounted($0) }
        }
        XCTAssertEqual(Set(mounted(view)), Set(nodes.map(\.id)))
        view.setZoom(0.49, anchor: view.bounds.origin)
        XCTAssertTrue(mounted(view).isEmpty)
        view.setZoom(0.5, anchor: view.bounds.origin)
        XCTAssertEqual(Set(mounted(view)), Set(nodes.map(\.id)))
    }

    func testAutoStyleRetainsPartialCandidatesAndFits() async throws {
        let folder = try scratch()
        let (model, _) = try model(at: folder, fixture: "presentation", roles: ["slideStyleAuto": "pc05b-partial"])
        var auto = NodeCatalog.makeNode(definitionID: "design.slideStyleAuto", position: .zero)
        auto.data.params["brief"] = "品牌开放日风格"
        XCTAssertTrue(model.apply(.addNodes([auto])))
        let nodeBody = try body(model, auto)
        XCTAssertTrue(CanvasBodyPresentation.canRun(nodeBody))
        let output = try await awaitRun(nodeBody)
        XCTAssertEqual(output.status, .review, output.notes ?? "")
        let candidates = try XCTUnwrap(output.result?["candidates"]?.arrayValue)
        let complete = candidates.filter { $0["ok"] == true }
        XCTAssertFalse(complete.isEmpty)
        XCTAssertLessThan(complete.count, candidates.count)
        let failed = try XCTUnwrap(candidates.first { $0["ok"] != true }?["id"])
        XCTAssertFalse(CanvasBodyPresentation.choose(failed, id: auto.id, model: model))
        XCTAssertGreaterThan(try XCTUnwrap(model.bodyHeights.heights(for: model, inset: 0)[auto.id]), CanvasNodeBody.compactThreshold)
    }

    func testHistoryListsImageReplayRestoresGroupAndKeepsOriginalFilename() async throws {
        let folder = try scratch()
        let (model, transport) = try model(at: folder, fixture: "image", roles: ["generate": "wf-gen-1"])
        model.insertTemplate(try XCTUnwrap(GraphTemplates.template("labs-kv")))
        let brief = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "io.brief" })
        let m1 = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "M1" })
        model.updateParams(brief.id, patch: ["value": "品牌开放日主视觉"])
        _ = try await awaitRun(body(model, m1))
        let history = model.runs.environment.historyDirectory
        let known = CanvasBodyHistoryArchive.mockIndex(model.sessions.jobs.records)
        let listing = CanvasBodyHistoryArchive.read(history, knownMock: known)
        let archived = try XCTUnwrap(listing.entries.first)
        XCTAssertTrue(archived.canRestore, archived.problems.joined(separator: "；"))
        XCTAssertEqual(archived.sourceLabel, "模拟")
        XCTAssertFalse(archived.candidates.isEmpty)
        let prepared = try CanvasBodyHistoryRestore.prepare(archived, history: history)
        let old = model.document, before = transport.calls.count
        let inserted = try CanvasBodyHistoryRestore.insert(prepared, model: model)
        XCTAssertEqual(Array(model.document.nodes.prefix(old.nodes.count)), old.nodes)
        XCTAssertEqual(Array(model.document.edges.prefix(old.edges.count)), old.edges)
        XCTAssertEqual(transport.calls.count, before)
        XCTAssertEqual(model.selection, [inserted])
        let node = try XCTUnwrap(model.document.nodes.first { $0.id == inserted })
        XCTAssertEqual(try body(model, node).visibleOutput?.mock, true)
        XCTAssertEqual(node.data.params["restoredFrom"]?["id"], .string(archived.id))
        XCTAssertEqual(model.document.edges.count, old.edges.count + 2)
        model.undo(); XCTAssertEqual(model.document, old)
        let filename = try XCTUnwrap(archived.candidates.first?["file"]?.stringValue)
        let export = try CanvasBodyExport(history: history, id: archived.id, filename: filename, kind: .image)
        XCTAssertEqual(export.name, "cand-1.png")
        let dest = folder.appendingPathComponent(export.name)
        try export.copy(to: dest)
        XCTAssertEqual(try Data(contentsOf: dest), try Data(contentsOf: XCTUnwrap(CanvasBodyArchiveFile.file(filename, id: archived.id, history: history))))
        try await capture(CanvasBodyHistoryDialog(model: model, initialListing: listing), width: Labs.sheetWidth,
                          height: Labs.settingsHeight, name: "04-运行历史")
    }

    /// 用户实测（2026-12-09）：弹窗打开时存档仍在后台读取，按「正在读取」一行定高，读完不再长高，只露出第一条。
    /// 读取中与读取后的理想高度必须一致，且容得下多条存档。
    func testHistoryDialogKeepsListHeightWhileLoading() throws {
        func ideal(_ listing: CanvasBodyHistoryArchive.Listing?) -> CGFloat {
            NSHostingController(rootView: CanvasBodyHistoryDialog(model: CanvasPageModel(dataDirectory: nil), initialListing: listing))
                .sizeThatFits(in: CGSize(width: Labs.sheetWidth, height: CGFloat.infinity)).height
        }
        let entries = (0..<6).map { index in
            CanvasBodyHistoryEntry(id: "e\(index)", item: .object(["kind": .string("m1"), "at": .string("2026-12-09T0\(index):00:00Z"),
                                                                    "title": .string("存档 \(index)")]), mock: false, problems: [])
        }
        let loading = ideal(nil), loaded = ideal(.init(entries: entries))
        XCTAssertEqual(loading, loaded, accuracy: 1, "读取中与读取后弹窗高度应一致")
        XCTAssertGreaterThanOrEqual(loading, CanvasBodyHistoryDialog.listHeight)
    }

    func testHistoryReportsCorruptionMissingFilesAndSymlinks() throws {
        let folder = try scratch()
        let history = folder.appendingPathComponent("history")
        for id in ["gone-file", "bad-json", "linked-file"] {
            try FileManager.default.createDirectory(at: history.appendingPathComponent(id), withIntermediateDirectories: true)
            let file = history.appendingPathComponent("\(id)/meta.json")
            let data: Data
            if id == "bad-json" { data = Data("{".utf8) }
            else {
                let item: JSONValue = ["id": .string(id), "at": "2026-12-08T12:00:00Z", "candidates": [["file": "cand-1.png"]]]
                data = try JSONEncoder().encode(item)
            }
            try data.write(to: file)
        }
        let outsideFile = folder.appendingPathComponent("outside.png")
        try XCTUnwrap(Data(base64Encoded: tinyPNG)).write(to: outsideFile)
        try FileManager.default.createSymbolicLink(at: history.appendingPathComponent("linked-file/cand-1.png"), withDestinationURL: outsideFile)
        let entries = CanvasBodyHistoryArchive.read(history, knownMock: ["missing-directory": true]).entries
        XCTAssertEqual(entries.count, 4)
        XCTAssertTrue(entries.allSatisfy { !$0.canRestore && !$0.problems.isEmpty })
        XCTAssertTrue(entries.first { $0.id == "gone-file" }?.problems.first?.contains("cand-1.png") == true)
        XCTAssertTrue(entries.first { $0.id == "bad-json" }?.problems.first?.contains("格式损坏") == true)
        XCTAssertTrue(entries.first { $0.id == "missing-directory" }?.problems.first?.contains("目录不存在") == true)
        XCTAssertNil(CanvasBodyArchiveFile.reference("/api/history/linked-file/cand-1.png", history: history))
        XCTAssertNil(CanvasBodyArchiveFile.reference("/api/history/gone-file/%2e%2e%2foutside.png", history: history))
        XCTAssertThrowsError(try CanvasBodyExport(history: history, id: "linked-file", filename: "cand-1.png", kind: .image))
    }

    func testProjectAssetReadFilterSampleAndParameterUndo() async throws {
        let folder = try scratch()
        let fixtures = folder.appendingPathComponent("workspace")
        let images = fixtures.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let png = try sampleAssetPNG()
        try png.write(to: images.appendingPathComponent("brand.png"))
        let workspace: JSONValue = ["projects": [["id": "brand-project", "mock": true], ["id": "empty"]], "assets": [
            ["id": "brand", "name": "品牌标志", "projectId": "brand-project", "mime": "image/png", "adopted": true],
            ["id": "other", "name": "其他项目", "projectId": "elsewhere", "mime": "image/png", "adopted": true],
            ["id": "pending", "name": "未采用", "projectId": "brand-project", "mime": "image/png", "adopted": false],
            ["id": "../outside", "name": "越界", "projectId": "brand-project", "mime": "image/png", "adopted": true]
        ]]
        let manifest = try JSONEncoder().encode(workspace)
        try manifest.write(to: fixtures.appendingPathComponent("workspace.json"))
        let source = CanvasProjectAssets(roots: [fixtures])
        XCTAssertEqual(CanvasProjectAssets.live.list(projectID: "brand-project"), .unavailable)
        XCTAssertEqual(source.list(projectID: "empty"), .available([]))
        XCTAssertEqual(source.list(projectID: nil), .noProject)
        let listing = source.list(projectID: "brand-project")
        guard case .available(let assets) = listing else { return XCTFail("未发现工作区项目素材") }
        XCTAssertEqual(assets.map(\.id), ["brand"])
        let asset = try XCTUnwrap(assets.first)
        XCTAssertTrue(asset.isSample)
        let dataURL = try asset.dataURL()
        let (model, _) = try model(at: folder, fixture: "image", roles: [:])
        model.switchProject("brand-project")
        let input = NodeCatalog.makeNode(definitionID: "io.image", position: .zero)
        XCTAssertTrue(model.apply(.addNodes([input])))
        try CanvasBodyAssetPicker.apply(dataURL, to: input.id, model: model)
        let params = try XCTUnwrap(model.document.nodes.first?.data.params)
        XCTAssertEqual(params["images"], .array([.string("data:image/png;base64," + png.base64EncodedString())]))
        XCTAssertEqual(params["value"], .null)
        model.undo(); XCTAssertEqual(model.document.nodes.first, input)
        XCTAssertEqual(try Data(contentsOf: fixtures.appendingPathComponent("workspace.json")), manifest)
        let link = images.appendingPathComponent("brand.png")
        try FileManager.default.removeItem(at: link)
        let outside = folder.appendingPathComponent("outside.png")
        try png.write(to: outside)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertThrowsError(try asset.dataURL())
    }

    func testNewSourcesUseTokens() throws {
        let base = root.appendingPathComponent("apps/macos/Sources/LabsDesign/Graph")
        let bodies = base.appendingPathComponent("Bodies")
        let names = ["CanvasBodyAssetPicker", "CanvasBodyHistory", "CanvasBodyHistoryRestore", "CanvasBodyPresentation", "CanvasBodySlideCache"]
        let files = names.map { bodies.appendingPathComponent($0 + ".swift") } + [base.appendingPathComponent("Integration/CanvasProjectAssets.swift")]
        let banned = #"(?:Color\s*\(\s*(?:hex|red|srgbRed|calibratedRed):|\.font\s*\(\s*\.system\s*\(|cornerRadius\s*:\s*[0-9]|\.cornerRadius\s*\(\s*[0-9])"#
        for file in files {
            XCTAssertNil(try String(contentsOf: file, encoding: .utf8).range(of: banned, options: .regularExpression), file.lastPathComponent)
        }
    }

    private func sampleAssetPNG() throws -> Data {
        let height = Labs.coverHeight, width = Labs.cardWidth
        let image = NSImage(size: CGSize(width: width, height: height), flipped: false) { bounds in
            NSColor(Labs.navy).setFill(); NSBezierPath(rect: bounds).fill()
            let mark = CGRect(x: bounds.midX - Labs.toolbarHeight / 2, y: bounds.midY - Labs.toolbarHeight / 2,
                              width: Labs.toolbarHeight, height: Labs.toolbarHeight)
            NSColor(Labs.sand).setFill(); NSBezierPath(ovalIn: mark).fill()
            NSColor(Labs.clay).setFill(); NSBezierPath(ovalIn: mark.insetBy(dx: Labs.radiusXL, dy: Labs.radiusXL)).fill()
            return true
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func capture<V: View>(_ view: V, width: CGFloat, height: CGFloat, name: String) async throws {
        let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Labs.paper))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(hasWebView(host), "界面层级不能包含 WKWebView：\(name)")
        guard let folder = ProcessInfo.processInfo.environment["LABS_PC07B_EVIDENCE"] else { return }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    private func hasWebView(_ root: NSView) -> Bool { root is WKWebView || root.subviews.contains(where: hasWebView) }
}
