import AppKit
import Combine
import LabsProjectStore
import LabsWebCapture
import SwiftUI
import WebKit

/// 正式入口与离线验收共用同一注入点。
struct CaptureServices {
    let engine: any WebCaptureEngine
    let store: any CaptureStore
    let bundleWriter: any FigmaBundleWriting
    var bridge: (any FigmaBridge)? = nil
    var delivery: CaptureFigmaDelivery? = nil
    var pluginDirectory: URL? = nil
    var isPreview = false
    /// 返回 true 表示已存在；应用适配器可转发 ProjectLibrary.save 的结果。
    let saveAsset: @MainActor (AssetDraft, AssetDestination) async throws -> Bool
}

private enum CaptureServicesKey: EnvironmentKey {
    static let defaultValue: CaptureServices? = nil
}

extension EnvironmentValues {
    var captureServices: CaptureServices? {
        get { self[CaptureServicesKey.self] }
        set { self[CaptureServicesKey.self] = newValue }
    }
}

struct CaptureScope: Equatable {
    let location: CaptureLocation
    let projectID: String?
    let writable: Bool
}

struct CaptureHistoryRow: Identifiable, Sendable {
    let record: CaptureRecord
    let folder: URL?
    var id: String { record.id }
    var thumbnail: URL? {
        guard let folder, let first = record.views.first else { return nil }
        return try? CaptureFiles.file(first.thumbnailName, in: folder)
    }
    var domain: String { URL(string: record.url)?.host ?? record.url }
}

struct CaptureDetail: Sendable {
    let manifest: CaptureManifest
    let folder: URL

    var viewports: [CaptureViewport] { CaptureViewport.allCases.filter { manifest.views[$0.rawValue] != nil } }
    var isExample: Bool { manifest.notes.hasPrefix("示意数据") }
    var partialReasons: [String] {
        guard manifest.status == .partial else { return [] }
        let reasons = manifest.failures + manifest.warnings + viewports.flatMap { manifest.views[$0.rawValue]?.warnings ?? [] }
        var seen = Set<String>()
        let unique = reasons.filter { !$0.isEmpty && seen.insert($0).inserted }
        return unique.isEmpty ? ["本次只保存了部分结果，抓取清单没有记录具体原因。"] : unique
    }

    func screenshot(_ viewport: CaptureViewport) -> URL? {
        guard let summary = manifest.views[viewport.rawValue] else { return nil }
        return try? CaptureFiles.file(summary.screenshot, in: folder)
    }
}

@MainActor
final class CaptureModel: ObservableObject {
    static let exampleURL = "https://example.com"
    static let bridgeUnavailable = "实时投递服务不可用，可先导出图层包。"

    @Published var address = ""
    @Published var sizes: CaptureSizes = .all
    @Published var scripts = true
    @Published private(set) var scope: CaptureScope?
    @Published private(set) var rows: [CaptureHistoryRow] = []
    @Published private(set) var selectedID: String?
    @Published private(set) var detail: CaptureDetail?
    @Published private(set) var stage: CaptureStage?
    @Published private(set) var captureMode: CaptureMode?
    @Published private(set) var cancelling = false
    @Published private(set) var failure: String?
    @Published private(set) var historyError: String?
    @Published private(set) var detailError: String?
    @Published private(set) var loadingHistory = false
    @Published private(set) var interactiveRecords: [CaptureRecord] = []
    @Published private(set) var bridgeState: FigmaBridgeState?
    @Published private(set) var queuedID: String?
    @Published private var deliverySnapshot: CaptureFigmaDelivery.Snapshot?
    private var deliverySubscription: AnyCancellable?

    let services: CaptureServices?
    private var operation: Task<Void, Never>?
    private var runID: UUID?
    private var historyLoad = UUID()
    private var selectionLoad = UUID()
    private var attempt: Attempt?

    private struct Attempt {
        let request: CaptureRequest
        let scope: CaptureScope
        let dataStore: WKWebsiteDataStore?
    }

    init(services: CaptureServices?) {
        self.services = services
        self.bridgeState = services?.bridge?.state
        deliverySubscription = services?.delivery?.$snapshot.sink { [weak self] snapshot in
            self?.bridgeState = snapshot.state
            self?.deliverySnapshot = snapshot
        }
    }

    var running: Bool { stage != nil }
    var canCancel: Bool { running && stage != .saving && !cancelling }
    var canRetry: Bool { attempt?.scope == scope && attempt != nil && failure != nil && !running }
    var canSendToFigma: Bool { detail != nil && services?.bridge != nil }

    func urlForBrowser() -> URL? {
        attempt = nil
        do {
            let url = try CaptureURLPolicy.normalize(address)
            failure = nil
            interactiveRecords = []
            return url
        } catch {
            failure = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func startQuick() -> Task<Void, Never>? { start(address, mode: .quick, dataStore: nil) }

    @discardableResult
    func startInteractive(_ url: URL, dataStore: WKWebsiteDataStore) -> Task<Void, Never>? {
        start(url.absoluteString, mode: .interactive, dataStore: dataStore)
    }

    @discardableResult
    func retry() -> Task<Void, Never>? {
        guard canRetry, let attempt else { return nil }
        return run(attempt)
    }

    func cancel() {
        guard canCancel else { return }
        cancelling = true
        operation?.cancel()
    }

    private func start(_ input: String, mode: CaptureMode, dataStore: WKWebsiteDataStore?) -> Task<Void, Never>? {
        guard !running else { return nil }
        attempt = nil
        failure = nil
        guard let scope, scope.writable else {
            failure = "抓取位置不可写，请选择不归属项目或切换到可写项目。"
            return nil
        }
        do {
            let request = CaptureRequest(url: try CaptureURLPolicy.normalize(input), sizes: sizes, scripts: scripts, mode: mode)
            return run(.init(request: request, scope: scope, dataStore: dataStore))
        } catch {
            failure = error.localizedDescription
            return nil
        }
    }

    private func run(_ attempt: Attempt) -> Task<Void, Never>? {
        guard let services else {
            failure = "网页抓取服务尚未接入。"
            return nil
        }
        self.attempt = attempt
        failure = nil
        captureMode = attempt.request.mode
        stage = .opening
        let id = UUID()
        runID = id
        let progress = progressHandler(for: id)
        let task = Task {
            defer {
                runID = nil; stage = nil; operation = nil; cancelling = false
            }
            do {
                try Task.checkCancellation()
                let output = try await services.engine.capture(attempt.request, dataStore: attempt.dataStore, progress: progress)
                try Task.checkCancellation()
                stage = .saving
                let store = services.store
                let record = try await Task.detached(priority: .userInitiated) {
                    try store.save(output, in: attempt.scope.location)
                }.value
                if attempt.request.mode == .interactive { interactiveRecords.insert(record, at: 0) }
                if scope == attempt.scope { await reload(preferredID: record.id) }
                self.attempt = nil
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? CaptureError) == .cancelled {
                    failure = CaptureError.cancelled.localizedDescription
                } else { failure = error.localizedDescription }
            }
        }
        operation = task
        return task
    }

    private func progressHandler(for id: UUID) -> @MainActor (CaptureStage) -> Void {
        { [weak self] stage in
            guard let self, self.runID == id, !self.cancelling, self.stage != .saving else { return }
            self.stage = stage
        }
    }

    func closeBrowser() {
        if captureMode == .interactive, !running {
            attempt = nil; failure = nil
        }
    }

    func setScope(_ scope: CaptureScope?) async {
        guard self.scope != scope else { return }
        self.scope = scope
        selectedID = nil; detail = nil; rows = []; detailError = nil; queuedID = nil
        selectionLoad = UUID()
        if !running { attempt = nil; failure = nil }
        await reload()
    }

    func reload(preferredID: String? = nil) async {
        let token = UUID()
        historyLoad = token
        historyError = nil
        guard let scope, let store = services?.store else { loadingHistory = false; return }
        loadingHistory = true
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try store.list(scope.location).map { record in
                    CaptureHistoryRow(record: record, folder: try? store.folderURL(for: record, in: scope.location))
                }
            }.value
            guard token == historyLoad else { return }
            loadingHistory = false
            rows = loaded
            if let row = loaded.first(where: { $0.id == (preferredID ?? selectedID) }) ?? loaded.first {
                await select(row)
            } else {
                selectionLoad = UUID()
                selectedID = nil; detail = nil; detailError = nil; queuedID = nil
            }
        } catch {
            guard token == historyLoad else { return }
            loadingHistory = false
            historyError = "无法读取抓取记录：\(error.localizedDescription)"
        }
    }

    func select(_ row: CaptureHistoryRow) async {
        guard let scope, let store = services?.store, rows.contains(where: { $0.id == row.id }) else { return }
        let token = UUID()
        selectionLoad = token
        if selectedID != row.id { detail = nil; queuedID = nil }
        detailError = nil
        selectedID = row.id
        do {
            let detail = try await Task.detached(priority: .userInitiated) {
                let manifest = try store.manifest(for: row.record, in: scope.location)
                let folder = try store.folderURL(for: row.record, in: scope.location)
                return CaptureDetail(manifest: manifest, folder: folder)
            }.value
            guard token == selectionLoad else { return }
            self.detail = detail
        } catch {
            guard token == selectionLoad else { return }
            detail = nil
            detailError = "无法打开抓取详情：\(error.localizedDescription)"
        }
    }

    func trash(_ row: CaptureHistoryRow, in origin: CaptureScope) async throws {
        guard origin.writable, let store = services?.store else { throw CaptureError.io("抓取位置不可写。") }
        try await Task.detached(priority: .userInitiated) { try store.trash(row.record, in: origin.location) }.value
        if scope == origin { await reload() }
    }

    func export(_ detail: CaptureDetail, to destination: URL) async throws {
        guard let writer = services?.bundleWriter else { throw CaptureError.io("图层包服务尚未接入。") }
        try await Task.detached(priority: .userInitiated) {
            try writer.writeBundle(captureFolder: detail.folder, to: destination)
        }.value
    }

    func refreshBridge() {
        let state = services?.bridge?.state
        if state != bridgeState { bridgeState = state }
    }

    func deliveryResult(for detail: CaptureDetail) -> CaptureFigmaDelivery.Result? {
        guard deliverySnapshot?.captureID == detail.manifest.id else { return nil }
        return deliverySnapshot?.result
    }

    func sendToFigma(_ detail: CaptureDetail) throws {
        if let delivery = services?.delivery { try delivery.send(detail); return }
        guard let bridge = services?.bridge else { throw CaptureError.io(Self.bridgeUnavailable) }
        defer { refreshBridge() }
        switch bridge.state {
        case .stopped, .failed: try bridge.start()
        case .listening, .connected: break
        }
        queuedID = try bridge.enqueue(captureFolder: detail.folder, title: detail.manifest.title)
    }

    func save(_ selection: CaptureAssetSelection, to destination: AssetDestination) async throws -> String {
        guard let services else { throw CaptureError.io("素材保存服务尚未接入。") }
        let drafts = selection.selectedItems
        guard !drafts.isEmpty else { throw CaptureError.io("请至少选择一项素材。") }
        var saved = 0, existing = 0
        var problems: [String] = []
        for item in drafts {
            do {
                let draft = try await Task.detached(priority: .userInitiated) { try item.draft() }.value
                if try await services.saveAsset(draft, destination) { existing += 1 }
                else { saved += 1 }
            } catch { problems.append("\(item.title)：\(error.localizedDescription)") }
        }
        let result = "已保存 \(saved) 项，\(existing) 项已存在。"
        if !problems.isEmpty {
            throw CaptureError.io("\(result)\n\(problems.count) 项未保存：\n\(problems.joined(separator: "\n"))")
        }
        return result
    }
}
