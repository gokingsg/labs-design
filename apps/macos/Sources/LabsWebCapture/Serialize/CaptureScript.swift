import Foundation
import WebKit

@MainActor
enum CaptureScript {
    static let isolated = WKContentWorld.world(name: "Labs 网页抓取")

    static func run(_ view: WKWebView, _ script: String, arguments: [String: Any] = [:],
                    world: WKContentWorld) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(script, arguments: arguments, in: nil, in: world) { result in
                continuation.resume(with: result.map { $0 as? String })
            }
        }
    }

    static func serializerSource() throws -> String {
        let signedBundle = Bundle.main.resourceURL?
            .appendingPathComponent("LabsDesign_LabsWebCapture.bundle", isDirectory: true)
            .appendingPathComponent("Resources/scripts/dom-serializer.js")
        if let signedBundle, let source = try? String(contentsOf: signedBundle, encoding: .utf8) { return source }
        guard let url = Bundle.module.url(forResource: "dom-serializer", withExtension: "js", subdirectory: "Resources/scripts"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw CaptureError.io("无法读取网页序列化脚本。")
        }
        return source
    }
}
