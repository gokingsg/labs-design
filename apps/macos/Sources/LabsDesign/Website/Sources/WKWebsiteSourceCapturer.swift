import Foundation
import LabsWebCapture
import LabsWebsiteCore

@MainActor final class WKWebsiteSourceCapturer: WebsiteSourceCapturing {
    private let engine: any WebCaptureEngine
    private let extractor: any WebsiteSourceExtracting
    private let store: any WebsiteSourceStoring

    convenience init(store: any WebsiteSourceStoring = FileWebsiteSourceStore()) {
        self.init(engine: WKWebCaptureEngine(serializer: WKPageSerializer()), store: store)
    }

    init(engine: any WebCaptureEngine, store: any WebsiteSourceStoring,
         extractor: any WebsiteSourceExtracting = WebsiteSourceExtractor()) {
        self.engine = engine; self.store = store; self.extractor = extractor
    }

    func capture(_ url: URL, project: WebsiteProject,
                 progress: @escaping @MainActor (WebsiteSourceProgress) -> Void) async throws -> WebsiteSource {
        try Task.checkCancellation()
        guard project.writable else { throw WebsiteError("项目为只读，不能采集网站来源。") }
        let target = try CaptureURLPolicy.normalize(url.absoluteString)
        progress(.loading)
        try Task.checkCancellation()

        var reportedCapture = false
        func reportCapture() {
            guard !reportedCapture, !Task.isCancelled else { return }
            reportedCapture = true
            progress(.capturing)
        }
        let output: CaptureOutput
        do {
            output = try await engine.capture(.init(url: target, sizes: .pc), dataStore: nil) { stage in
                switch stage {
                case .stabilizing, .screenshot, .serializing, .archiving, .saving: reportCapture()
                case .opening, .loading, .retrying: break
                }
            }
        } catch CaptureError.cancelled { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            throw error // 不掩盖引擎给出的加载/网络错误原因。
        }
        try Task.checkCancellation()
        reportCapture() // 替身或其他引擎可能不报告细分阶段。
        try Task.checkCancellation()
        progress(.extracting)
        let extractor = self.extractor
        let extraction = try await Self.background { try extractor.extract(figmaImport: output.figmaImport) }
        try Task.checkCancellation()

        let manifest = output.manifest, kit = extraction.kit
        var seen: Set<String> = []
        let warnings = (manifest.warnings + (manifest.views["pc"]?.warnings ?? []) + manifest.failures + extraction.warnings)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        let record = WebsiteSourceRecord(id: "src_" + UUID().uuidString.lowercased().prefix(8), url: target.absoluteString,
            finalURL: manifest.finalURL, title: extraction.title.isEmpty ? manifest.title : extraction.title, capturedAt: manifest.capturedAt,
            status: manifest.status == .partial ? .partial : .complete,
            counts: .init(texts: kit.texts.count, icons: kit.icons.count, images: kit.images.count, colors: kit.colors.count,
                          sections: kit.sections.count), warnings: warnings)
        progress(.saving)
        let store = self.store
        return try await Self.background {
            try store.save(extraction, record: record, screenshot: output.screenshots[.pc], thumbnail: output.thumbnails[.pc], project)
        }
    }

    private static func background<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try work()
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}
