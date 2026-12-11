import AppKit
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

/// 仅供测试的合成来源，所有标题均标注「测试示例」。
@MainActor
struct WC14Fixture {
    let base: WC06Fixture
    let capturer: WC14Capturer
    var model: WebsiteCanvasModel { base.model }

    init(writable: Bool = true, inference: Bool = true) throws {
        let store = WC14SourceStore()
        let pngA = try WC06Fixture.png(seed: 74)
        let pngB = try WC06Fixture.png(seed: 210)
        let kit = WebsiteSourceKit(
            texts: [
                .init(id: "txt_1", role: .heading, level: 1, text: "让城市与设计相遇"),
                .init(id: "txt_2", role: .body, text: "在开放日探索展览、工作坊与社区合作，发现设计如何改变日常。"),
                .init(id: "txt_3", role: .button, text: "预约参观", href: "https://example.com/visit"),
                .init(id: "txt_4", role: .navigation, text: "展览活动"),
                .init(id: "txt_5", role: .caption, text: "设计开放日现场"),
            ],
            icons: [
                .init(id: "ico_1", file: "icons/circle.svg", mime: "image/svg+xml", width: 24, height: 24, label: "圆形标识"),
                .init(id: "ico_2", file: "icons/diamond.svg", mime: "image/svg+xml", width: 24, height: 24, label: "方向标识"),
            ],
            images: [
                .init(id: "img_1", file: "images/a.png", mime: "image/png", width: 64, height: 42, alt: "展览主视觉", bytes: pngA.count),
                .init(id: "img_2", file: "images/b.png", mime: "image/png", width: 64, height: 42, alt: "工作坊海报", bytes: pngB.count),
            ],
            colors: [
                .init(hex: "#F8F6F1", role: .background, share: 0.65),
                .init(hex: "#E9DFCE", role: .surface, share: 0.23),
                .init(hex: "#282E34", role: .text, share: 0.68),
                .init(hex: "#386B65", role: .accent, share: 0.12),
                .init(hex: "#C2BAA9", role: .border, share: 0.08),
            ],
            sections: [.init(index: 0, tag: "header", hint: .hero, top: 0, height: 440, headings: ["txt_1"], images: ["img_1"])])
        let extraction = WebsiteSourceExtraction(title: "设计开放日（测试示例）", kit: kit, files: [
            "icons/circle.svg": Self.svg(##"<circle cx="12" cy="12" r="9" fill="#386B65"/>"##),
            "icons/diamond.svg": Self.svg(##"<path d="M12 2L22 12L12 22L2 12Z" fill="#BD744C"/>"##),
            "images/a.png": pngA, "images/b.png": pngB,
        ])
        let capturer = WC14Capturer(store: store, extraction: extraction)
        self.capturer = capturer
        base = try WC06Fixture(writable: writable, sources: store, capturer: { capturer },
                               inferrer: inference ? WC14Inferrer() : nil)
    }

    private static func svg(_ shape: String) -> Data {
        Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">\(shape)</svg>".utf8)
    }

    func capture(_ address: String = "example.com", mode: WebsiteSourceFlow.CaptureMode = .reference) async throws -> WebsiteSource? {
        try await WebsiteSourceFlow.capture(WebsiteSourceFlow.normalize(address), mode: mode, model: model)
    }

    func waitForCapture() async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while model.sourceState != .running(.capturing), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try XCTUnwrap(model.sourceState == .running(.capturing) ? true : nil, "采集没有进入抓取页面步骤")
    }
}

final class WC14SourceStore: WebsiteSourceStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var sources: [WebsiteSource] = []

    func list(_ project: WebsiteProject) throws -> [WebsiteSource] { lock.withLock { sources } }

    func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
              _ project: WebsiteProject) throws -> WebsiteSource {
        let folder = project.root.appendingPathComponent(".labs/website-sources/\(record.id)", isDirectory: true)
        let source = WebsiteSource(record: record, kit: extraction.kit, folder: folder)
        for (path, data) in extraction.files {
            let url = source.fileURL(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        try thumbnail?.write(to: source.thumbnail)
        lock.withLock { sources.insert(source, at: 0) }
        return source
    }

    func delete(_ sourceID: String, _ project: WebsiteProject) throws {
        try lock.withLock {
            guard let index = sources.firstIndex(where: { $0.record.id == sourceID }) else { return }
            try FileManager.default.removeItem(at: sources[index].folder)
            sources.remove(at: index)
        }
    }
}

@MainActor
final class WC14Capturer: WebsiteSourceCapturing {
    enum Outcome { case success, failure, waitForCancellation, waitForRelease }
    var outcome = Outcome.success
    private var paused: AsyncStream<Void>.Continuation?

    func release() { paused?.finish() }
    private(set) var steps: [WebsiteSourceProgress] = []
    private(set) var lastURL: URL?
    private var number = 0
    private let extraction: WebsiteSourceExtraction
    private let store: WC14SourceStore

    init(store: WC14SourceStore, extraction: WebsiteSourceExtraction) {
        self.store = store; self.extraction = extraction
    }

    func capture(_ url: URL, project: WebsiteProject,
                 progress: @escaping @MainActor (WebsiteSourceProgress) -> Void) async throws -> WebsiteSource {
        lastURL = url
        steps = []
        for step in [WebsiteSourceProgress.loading, .capturing, .extracting, .saving] {
            steps.append(step)
            progress(step)
            if step == .capturing {
                switch outcome {
                case .failure: throw WebsiteError("测试示例：网页访问超时。")
                case .waitForCancellation: try await Task.sleep(for: .seconds(60))
                case .waitForRelease:
                    let (stream, continuation) = AsyncStream<Void>.makeStream()
                    paused = continuation
                    var iterator = stream.makeAsyncIterator()
                    _ = await iterator.next()
                    paused = nil
                    try Task.checkCancellation()
                case .success: break
                }
            }
        }
        number += 1
        var extraction = extraction
        if number.isMultiple(of: 2) {
            extraction.title = "城市展览（测试示例）"
            extraction.kit.texts[0].text = "用展览记录城市"
            extraction.kit.colors[3].hex = "#BD744C"
        }
        let kit = extraction.kit
        let warnings = number.isMultiple(of: 2) ? ["测试示例：有 1 张页面图片下载失败。"] : []
        let record = WebsiteSourceRecord(id: String(format: "src_%08x", number), url: url.absoluteString, finalURL: url.absoluteString,
                                         title: extraction.title, capturedAt: Date().addingTimeInterval(-Double(number) * 60),
                                         status: warnings.isEmpty ? .complete : .partial,
                                         counts: .init(texts: kit.texts.count, icons: kit.icons.count, images: kit.images.count,
                                                       colors: kit.colors.count, sections: kit.sections.count), warnings: warnings)
        return try store.save(extraction, record: record, screenshot: nil,
                              thumbnail: WC06Fixture.png(seed: warnings.isEmpty ? 79 : 168, height: 36), project)
    }
}

private struct WC14Inferrer: WebsiteWireframeInferring {
    func infer(_ kit: WebsiteSourceKit, ids: inout WebsiteIDGenerator) -> WebsiteInference {
        var block = BlockPresets.makeBlock("hero-split", ids: &ids)!
        let heading = block.elements.firstIndex { $0.kind == .heading }!
        block.elements[heading].text = kit.texts.first?.text ?? ""
        return WebsiteInference(blocks: [block], notes: ["测试示例：推断替身。"])
    }
}
