import AppKit
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class AppsLibraryTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    private func root() throws -> URL {
        let root = Self.repo.appendingPathComponent("apps/macos/.build/pc10-tmp/apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func environment(_ root: URL) throws -> (CanvasRunEnvironment, MockAlphaTransport) {
        let alpha = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([
            InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test")),
            InMemoryCredentialStore.key(role: "refine", project: "4076"): ("wf-ref-1", .token("test")),
        ])
        return (CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: root.appendingPathComponent("history"),
                                    liveTransport: { alpha }, credentials: { credentials }, executors: StandardExecutors.all), alpha)
    }

    func testTemplatePublishReplayAndTaskNavigation() async throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let (environment, alpha) = try environment(root)
        let records = CanvasJobs(root: root)
        let library = AppsLibraryModel(root: root, environment: environment, records: records)
        let template = try XCTUnwrap(GraphTemplates.template("labs-kv"))
        let canvas = CanvasPageModel(environment: environment, dataDirectory: root, jobs: records)
        canvas.insertTemplate(template)
        let graph = PublishedGraph(canvas.document)
        let release1 = try await library.publish(id: nil, name: template.name, description: "离线回放验收，不调用真实平台。", graph: graph)
        let app = try XCTUnwrap(library.selected)
        XCTAssertEqual(release1.definition.fields.map(\.label), ["活动需求", "参考图片", "修改说明"])
        XCTAssertEqual(release1.version, 1)
        let release2 = try await library.publish(id: app.id, name: app.name, description: app.description ?? "", graph: graph)
        XCTAssertEqual(release2.version, 2)
        XCTAssertEqual(library.selected?.versions.map(\.version), [1, 2])
        library.select(app, version: 1)
        for field in release1.definition.fields where field.required {
            library.inputs[field.key] = field.key.hasSuffix(".instruction") ? "将主标题改成「同行 2026」" : "主视觉示例：云海、晨光、群山与「同行」主题。"
        }
        let snapshots = ProcessInfo.processInfo.environment["PC10_SNAPSHOTS"] == "1"
        if snapshots {
            _ = NSApplication.shared
            try await render(AppsPublishDialog(graph: graph, selectedID: nil, library: library), width: 760, height: 690, name: "发布对话框")
            try await render(AppsLibraryPage(library: library, projects: []), width: 1050, height: 790, name: "应用库与运行表单")
        }
        let submitted = await library.run(labsProject: "pc10-test", requestID: "pc10-replay")
        let queued = try XCTUnwrap(submitted, library.issue ?? "")
        XCTAssertTrue(queued.mock == true)
        for _ in 0..<400 where records.record(queued.id)?.finishedAt == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let job = try XCTUnwrap(library.job)
        XCTAssertEqual(job.status, .succeeded, job.error ?? "")
        XCTAssertEqual(job.completedNodes, release1.definition.order)
        XCTAssertEqual(job.currentNode, release1.definition.order.last)
        XCTAssertTrue(job.mock == true)
        let candidate = try XCTUnwrap(job.result?["candidates"]?.arrayValue?.first)
        let picture = try XCTUnwrap(CanvasBodyPicture(value: candidate, title: "回放图"))
        let decodedImage = await CanvasBodyImageLoader.shared.image(picture.source, history: environment.historyDirectory, pixels: 160)
        XCTAssertNotNil(decodedImage, "回放图必须能由应用库的缩略图加载器解码")
        let workflowCalls = alpha.calls.filter { $0.operation == "run" }.map(\.workflowId)
        XCTAssertEqual(workflowCalls, ["wf-gen-1", "wf-ref-1"])
        let nativeRecord = try XCTUnwrap(records.record(queued.id))
        XCTAssertEqual(nativeRecord.source, "canvas")
        XCTAssertEqual(nativeRecord.name, "应用 · 主视觉生成与精修 v1")
        XCTAssertEqual(nativeRecord.app, .init(id: app.id, name: template.name, version: 1))
        XCTAssertEqual(nativeRecord.projectId, "pc10-test")
        XCTAssertEqual(nativeRecord.status, .review)
        XCTAssertEqual(nativeRecord.completed, release1.definition.order)
        XCTAssertTrue(nativeRecord.mock)
        XCTAssertFalse(nativeRecord.candidates.isEmpty)
        let raw = try JSONValue.parse(Data(contentsOf: CanvasDataDirectory.canvas(in: root).appendingPathComponent("jobs.json")))
        XCTAssertEqual(raw.arrayValue?.first?["app"]?["version"], 1)
        XCTAssertEqual(raw.arrayValue?.first?["version"], .null)
        let restoredRecords = CanvasJobs(root: root)
        let opened = try XCTUnwrap(restoredRecords.record(queued.id))
        let restoredLibrary = AppsLibraryModel(root: root, environment: environment, records: restoredRecords)
        let navigation = AppModel()
        TasksPage.openRecord(opened, navigation: navigation, apps: { restoredLibrary })
        XCTAssertEqual(navigation.route, .apps)
        XCTAssertNil(navigation.canvasRequest)
        await restoredLibrary.refresh()
        XCTAssertEqual(restoredLibrary.version?.version, 1)
        XCTAssertEqual(restoredLibrary.job?.id, queued.id)
        XCTAssertEqual(restoredLibrary.job?.result, job.result)
        if snapshots {
            try await render(AppsRunResult(job: job, definition: release1.definition, history: environment.historyDirectory)
                .padding(Labs.pagePadding).background(Labs.paper), width: 760, height: 390, name: "模拟回放结果")
            try await render(TasksPage(projectsOverride: [], jobs: restoredRecords).environmentObject(navigation),
                       width: 1050, height: 700, name: "任务记录")
        }
    }

    func testJobRestartKeepsUnknownFieldsAndOldRecordsWithoutApp() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let records = CanvasJobs(root: root)
        let event = CanvasRunStart(mode: .live, nodeID: nil, document: GraphDocument(), alphaProject: "4076")
        let old = records.start(event, project: nil, history: root)
        let app = records.start(event, project: nil, history: root, app: .init(id: "app", name: "应用", version: 1), mock: true)
        let file = CanvasDataDirectory.canvas(in: root).appendingPathComponent("jobs.json")
        let raw = try XCTUnwrap(try JSONValue.parse(Data(contentsOf: file)).arrayValue)
        let enriched: JSONValue = .array(raw.map { record in
            var fields = record.objectValue ?? [:]
            fields["future"] = ["data": true]
            if var app = fields["app"]?.objectValue { app["future"] = 42; fields["app"] = .object(app) }
            return .object(fields)
        })
        try JSONEncoder().encode(enriched).write(to: file)
        let reopened = CanvasJobs(root: root)
        XCTAssertNil(reopened.record(old)?.app)
        let navigation = AppModel()
        TasksPage.openRecord(try XCTUnwrap(reopened.record(old)), navigation: navigation, apps: {
            XCTFail("旧记录不应打开应用库")
            return .appDefault()
        })
        XCTAssertEqual(navigation.route, .canvas)
        XCTAssertEqual(reopened.record(app)?.app?.version, 1)
        XCTAssertEqual(reopened.record(app)?.status, .interrupted)
        let persisted = try XCTUnwrap(try JSONValue.parse(Data(contentsOf: file)).arrayValue)
        XCTAssertTrue(persisted.allSatisfy { $0["future"]?["data"] == true })
        XCTAssertEqual(persisted.first { $0["id"]?.stringValue == app }?["app"]?["future"], 42)
    }

    func testAppsOnlyUseLabsTokens() throws {
        let directory = Self.repo.appendingPathComponent("apps/macos/Sources/LabsDesign/Apps")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        let patterns = [#"\b(?:NS|CG|UI)?Color\s*\(\s*(?:hex|red|white|green|blue)\s*:"#,
                        #"\b(?:NS|CG|UI)?Color\s*\.\s*(?:white|black|gray|red|blue|green|orange|purple|primary|secondary)\b"#,
                        #"(?:\bLabs\.font\s*\(\s*\d|\.system\s*\(\s*size\s*:|cornerRadius\s*:\s*\d)"#,
                        #"URLSession|WKWebView"#]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for pattern in patterns { XCTAssertNil(text.range(of: pattern, options: .regularExpression), "\(file.lastPathComponent) 命中 \(pattern)") }
        }
    }

    private func render(_ content: some View, width: CGFloat, height: CGFloat, name: String) async throws {
        let host = NSHostingView(rootView: content.environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: width, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, width)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: Self.repo.appendingPathComponent("docs/evidence/PC10/\(name).png"), options: .atomic)
    }
}
