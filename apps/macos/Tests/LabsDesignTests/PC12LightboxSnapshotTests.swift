import AppKit
import SwiftUI
import XCTest
@testable import LabsDesign

/// 用户实测（2026-12-09）：预览窗口翻页放到图片两侧；M2 有精修前对照图时不翻页，改为按住对比。
@MainActor
final class PC12LightboxSnapshotTests: XCTestCase {
    private static let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"

    private func render(_ selection: CanvasBodyLightbox.Selection, name: String) async throws {
        let history = URL(fileURLWithPath: NSTemporaryDirectory())
        let host = NSHostingView(rootView: CanvasBodyLightbox(selection: selection, history: history))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: host.frame.width, height: host.frame.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<5 { try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded() }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        if let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] {
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name), options: .atomic)
        }
    }

    func testCandidatePreviewWithSideArrows() async throws {
        let pictures = ["阳台团圆夜", "月下赏灯游", "月饼分享时刻"].map { CanvasBodyPicture(Self.png, title: $0) }
        try await render(.init(images: pictures, index: 0, label: "模拟", plan: "测试用候选（模拟）。",
                               exports: [], offset: 0, selected: 0, select: { _ in }), name: "预览-M1候选.png")
    }

    func testRefinePreviewHoldToCompare() async throws {
        let pictures = [CanvasBodyPicture(Self.png, title: "精修前"), CanvasBodyPicture(Self.png, title: "精修结果")]
        try await render(.init(images: pictures, index: 1, label: "模拟", plan: nil, offset: 1), name: "预览-M2对比.png")
    }
}
