import Foundation
import WebKit

/// 每次抓取独立持有离屏窗口；只返回内存产物，实际落盘交由 CaptureStore。
@MainActor public final class WKWebCaptureEngine: WebCaptureEngine {
    struct Timing {
        var initial: Duration = .seconds(45)
        var retry: Duration = .seconds(15)
        var total: Duration = .seconds(120)
    }

    private let serializer: any PageSerializer
    private let resolver: CaptureDNS.Resolver
    private let timing: Timing
    // 只供本地 XCTest 使用；公开构造器始终走 HTTP(S) 导航。
    private let fixture: URL?

    public convenience init(serializer: any PageSerializer) {
        self.init(serializer: serializer, resolver: { try await CaptureDNS.resolve($0) })
    }

    init(serializer: any PageSerializer, resolver: @escaping CaptureDNS.Resolver,
         fixture: URL? = nil, timing: Timing = Timing()) {
        self.serializer = serializer
        self.resolver = resolver
        self.fixture = fixture
        self.timing = timing
    }

    public func capture(_ request: CaptureRequest, dataStore: WKWebsiteDataStore?,
                        progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> CaptureOutput {
        guard !Task.isCancelled else { throw CaptureError.cancelled }
        let target = try CaptureURLPolicy.normalize(request.url.absoluteString)
        guard let host = target.host else { throw CaptureError.invalidURL("请输入有效的网页地址。") }
        let context = Run()
        defer { context.closeSurface() }
        do {
            let output = try await CaptureDeadline<CaptureOutput>().run(
                for: timing.total, failure: CaptureError.loadFailed("网页抓取超时，请稍后重试。"),
                abort: { context.closeSurface() }
            ) {
                try await self.collect(request, target: target, host: host, dataStore: dataStore,
                                       context: context, progress: progress)
            }
            try Task.checkCancellation()
            return output
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { throw CaptureError.cancelled }
            throw error
        }
    }

    private func collect(_ request: CaptureRequest, target: URL, host: String, dataStore: WKWebsiteDataStore?,
                         context: Run, progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> CaptureOutput {
        try Task.checkCancellation()
        progress(.opening)
        let source = try Self.captureScript()
        let startedAt = Date()
        var completed: [CapturedViewport] = []
        var errors: [(CaptureViewport, CaptureError)] = []
        for viewport in request.sizes.viewports {
            try Task.checkCancellation()
            defer { context.closeSurface() }
            do {
                progress(.loading(viewport))
                let finalURL = try await navigate(target, host: host, viewport: viewport, scripts: request.scripts,
                                                source: source, dataStore: dataStore, context: context, progress: progress)
                guard let surface = context.surface else { throw CaptureError.cancelled }
                try Task.checkCancellation()
                progress(.stabilizing(viewport))
                try await Self.stage(.loadFailed("无法稳定网页内容。")) {
                    try await surface.stabilize(source: source, scripts: request.scripts)
                }
                try Task.checkCancellation()
                progress(.screenshot(viewport))
                let images = try await Self.stage(.io("无法生成网页截图。")) { try await surface.screenshots() }
                try Task.checkCancellation()
                progress(.serializing(viewport))
                let serialized = try await Self.stage(.loadFailed("无法提取网页图层。")) {
                    try await self.serializer.serialize(surface.web, viewport: viewport)
                }
                try Task.checkCancellation()
                progress(.archiving(viewport))
                // CP2 在 serialize 内完成素材归档；这一阶段把素材表写进图层包的内存 JSON。
                let viewJSON = try await Task.detached(priority: .userInitiated) {
                    try CaptureAssembly.encodeView(serialized)
                }.value
                try Task.checkCancellation()
                completed.append(CapturedViewport(viewport: viewport, finalURL: finalURL, serialized: serialized,
                    viewJSON: viewJSON, screenshot: images.full, thumbnail: images.thumb, clipped: images.clipped))
            } catch {
                if Task.isCancelled || Self.isCancellation(error) { throw CaptureError.cancelled }
                if let rejected = error as? EntryRejected { throw rejected.reason }
                errors.append((viewport, error as? CaptureError ?? .loadFailed("无法抓取网页。")))
            }
        }
        guard !completed.isEmpty else { throw errors.first?.1 ?? CaptureError.loadFailed("无法抓取网页。") }
        try Task.checkCancellation()
        progress(.saving)
        let views = completed, failures = errors
        return try await Task.detached(priority: .userInitiated) {
            try CaptureAssembly.output(request: request, target: target, capturedAt: startedAt, views: views, errors: failures)
        }.value
    }

    private func navigate(_ target: URL, host: String, viewport: CaptureViewport, scripts: Bool,
                          source: String, dataStore: WKWebsiteDataStore?, context: Run,
                          progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> URL {
        for (attempt, timeout) in [timing.initial, timing.retry].enumerated() {
            do {
                return try await CaptureDeadline<URL>().run(for: timeout, failure: URLError(.timedOut), abort: {
                    if let surface = context.surface { surface.navigation.stop(surface.web) }
                }) {
                    do { try await CaptureDNS.check(host, using: self.resolver) }
                    catch let error as CaptureError {
                        // 入口解析到保留地址时拒绝整个请求，不能换另一个宽度重新碰运气。
                        if case .blocked = error { throw EntryRejected(reason: error) }
                        throw error
                    }
                    if context.surface == nil {
                        context.surface = CaptureSurface(viewport: viewport, scripts: scripts, source: source,
                            dataStore: dataStore, resolver: self.resolver, fixture: self.fixture)
                    }
                    guard let surface = context.surface else { throw CaptureError.cancelled }
                    let final = try await surface.navigation.loadValidated(target, host: host, in: surface.web)
                    return self.fixture == nil ? try CaptureURLPolicy.normalize(final.absoluteString) : target
                }
            } catch {
                if Task.isCancelled || Self.isCancellation(error) { throw CaptureError.cancelled }
                if let surface = context.surface { surface.navigation.stop(surface.web) }
                if error is EntryRejected { throw error }
                // HTTP、MIME 与策略错误已在委托中给出明确原因，不改写为超时。
                if let captureError = error as? CaptureError { throw captureError }
                if attempt == 1 {
                    throw CaptureError.loadFailed("网页连接超时，自动重试后仍未能打开 \(host)，请稍后重试")
                }
                guard CaptureNavigation.retryable(error) else {
                    throw CaptureError.loadFailed("无法打开网页，请检查网址后重试。")
                }
                progress(.retrying)
            }
        }
        throw CaptureError.loadFailed("无法打开网页。")
    }

    private static func stage<T>(_ failure: CaptureError, _ body: () async throws -> T) async throws -> T {
        do { return try await body() }
        catch {
            if Task.isCancelled || isCancellation(error) { throw CaptureError.cancelled }
            throw error as? CaptureError ?? failure
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? CaptureError) == .cancelled
    }

    private static func captureScript() throws -> String {
        let bundleURL = Bundle.main.resourceURL?.appendingPathComponent("LabsDesign_LabsWebCapture.bundle")
        let appBundle = bundleURL.flatMap { Bundle(url: $0) }
        let script = (appBundle ?? .module).url(forResource: "capture-state", withExtension: "js", subdirectory: "Resources/scripts")
        guard let script, let source = try? String(contentsOf: script, encoding: .utf8) else {
            throw CaptureError.io("无法读取网页抓取脚本。")
        }
        return source
    }

    private struct EntryRejected: Error { let reason: CaptureError }

    @MainActor private final class Run {
        var surface: CaptureSurface?
        func closeSurface() { surface?.close(); surface = nil }
    }
}
