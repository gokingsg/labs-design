import AppKit
import LabsWebCapture

@MainActor enum CaptureLiveServices {
    private static let engine = WKWebCaptureEngine(serializer: WKPageSerializer())
    private static let store = FileCaptureStore()
    private static let writer = FigmaBundleWriter()
    private static let delivery = CaptureFigmaDelivery(bridge: LocalFigmaBridge())
    private static let terminationObserver = NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated { delivery.bridge.stop() } }

    static func make(library: ProjectLibrary, resourceHost: Bundle = .main) -> CaptureServices {
        _ = terminationObserver
        return CaptureServices(engine: engine, store: store, bundleWriter: writer, bridge: delivery.bridge,
                               delivery: delivery, pluginDirectory: pluginDirectory(in: resourceHost)) { draft, destination in
            try await library.save(draft, to: destination).alreadyExisted
        }
    }

    // 发布包内为嵌套资源，SwiftPM 开发时为可执行文件旁的资源包。
    static func pluginDirectory(in host: Bundle = .main) -> URL? {
        let name = "LabsDesign_LabsWebCapture.bundle"
        let roots = [host.resourceURL, host.executableURL?.deletingLastPathComponent()].compactMap { $0 }
        for root in roots {
            guard let resources = Bundle(url: root.appendingPathComponent(name))?.resourceURL else { continue }
            let folder = resources.appendingPathComponent("Resources/figma-importer", isDirectory: true)
            if FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("manifest.json").path) { return folder }
        }
        return nil
    }
}

/// 桥接只有一个事件订阅和一个任务槽；状态随应用而非详情页存活。
@MainActor final class CaptureFigmaDelivery: ObservableObject {
    enum Result: Equatable {
        case queued, taken, succeeded([CaptureViewport: Int]), failed(String)

        var text: String {
            switch self {
            case .queued: return "已排队，等待插件取走。"
            case .taken: return "已被插件取走，正在导入。"
            case let .succeeded(counts):
                let widths = CaptureViewport.allCases.compactMap { view in counts[view].map { "\(view.title) \($0) 个节点" } }
                return "导入成功：\(widths.joined(separator: "、"))。"
            case let .failed(reason): return "投递失败：\(reason)"
            }
        }

        var pending: Bool { self == .queued || self == .taken }
    }

    struct Snapshot: Equatable {
        var state: FigmaBridgeState = .stopped
        var captureID: String?
        var queueID: String?
        var result: Result?
    }

    let bridge: LocalFigmaBridge
    @Published private(set) var snapshot: Snapshot

    init(bridge: LocalFigmaBridge) {
        self.bridge = bridge
        snapshot = Snapshot(state: bridge.state)
        bridge.onStateChange = { [weak self] state in self?.update(state) }
        bridge.onEvent = { [weak self] event in self?.receive(event) }
    }

    func send(_ detail: CaptureDetail) throws {
        try bridge.start()
        // 仅在入队成功后替换原任务；无效文件不覆盖正在进行的投递。
        let id = try bridge.enqueue(captureFolder: detail.folder, title: detail.manifest.title)
        snapshot = Snapshot(state: bridge.state, captureID: detail.manifest.id, queueID: id, result: .queued)
    }

    private func update(_ state: FigmaBridgeState) {
        var next = snapshot
        next.state = state
        if case let .failed(reason) = state, next.result?.pending == true { next.result = .failed(reason) }
        snapshot = next
    }

    private func receive(_ event: LocalFigmaBridge.Event) {
        let id: String, result: Result
        switch event {
        case .taken(let task): (id, result) = (task, .taken)
        case .succeeded(let task, let counts): (id, result) = (task, .succeeded(counts))
        case .failed(let task, let reason): (id, result) = (task, .failed(reason))
        }
        guard snapshot.queueID == id else { return }
        snapshot.result = result
    }
}
