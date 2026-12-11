import XCTest
@testable import LabsWebCapture

/// 打包后的资源包结构（build-app.sh 把 SwiftPM 资源包放进 Contents/Resources）。
final class CP7PackagedResourceTests: XCTestCase {
    @MainActor func testSerializerLoadsFromPackagedBundleLayout() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/cp7-tmp/packaged-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appendingPathComponent("LabsDesign_LabsWebCapture.bundle/Contents", isDirectory: true)
        let scripts = contents.appendingPathComponent("Resources/Resources/scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "LabsDesign-LabsWebCapture-resources", "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let marker = "/* 打包结构标记 */ function serializeDOM() {}"
        try marker.write(to: scripts.appendingPathComponent("dom-serializer.js"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try CaptureScript.serializerSource(appResources: root), marker)
    }
}
