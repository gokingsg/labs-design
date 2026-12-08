import Foundation
import LabsAlpha

/// 测试临时目录：一律放在仓库内 `apps/macos/.build/pc11-tmp/`（卫生要求，不写 /tmp）。
enum Pc11Temp {
    static let root: URL = {
        // 本文件位于 apps/macos/Tests/LabsAlphaTests/，上三级即 apps/macos
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/pc11-tmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// 建一个独立子目录；调用方负责在 tearDown 里 `removeItem`。
    static func subdirectory(_ name: String = UUID().uuidString) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// 内存会话存储（测试用，不碰 Keychain）。
final class InMemoryLoginStorage: AlphaLoginStorage, @unchecked Sendable {
    var saved: String?
    var failRead = false
    var failWrite = false
    var failClear = false
    struct FakeError: Error {}
    func read() throws -> String? {
        if failRead { throw FakeError() }
        return saved
    }
    func write(_ session: String) throws {
        if failWrite { throw FakeError() }
        saved = session
    }
    func clear() throws {
        if failClear { throw FakeError() }
        saved = nil
    }
}

/// 轮询等待异步状态到位（避免固定 sleep 造成的偶发失败）。
func waitForCondition(_ timeout: TimeInterval = 3, _ condition: @escaping @Sendable () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return condition()
}
