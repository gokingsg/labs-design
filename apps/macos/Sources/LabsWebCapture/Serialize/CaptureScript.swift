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

    /// 应用包内资源包的结构是 `LabsDesign_LabsWebCapture.bundle/Contents/Resources/Resources/scripts/`，
    /// 必须经 `Bundle(url:)` 取 resourceURL，不能直接拼路径（打包验收发现，2026-12-11）。
    /// 找不到时才退回 `Bundle.module`：它在应用包内会去 .app 根目录找，分发到别的机器上会直接中止。
    static func serializerSource(appResources: URL? = Bundle.main.resourceURL) throws -> String {
        if let bundle = appResources.flatMap({ Bundle(url: $0.appendingPathComponent("LabsDesign_LabsWebCapture.bundle")) }),
           let url = bundle.url(forResource: "dom-serializer", withExtension: "js", subdirectory: "Resources/scripts"),
           let source = try? String(contentsOf: url, encoding: .utf8) { return source }
        guard let url = Bundle.module.url(forResource: "dom-serializer", withExtension: "js", subdirectory: "Resources/scripts"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw CaptureError.io("无法读取网页序列化脚本。")
        }
        return source
    }
}
