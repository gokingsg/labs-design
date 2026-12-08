import Foundation

/// 测试临时目录：一律放在仓库内 `apps/macos/.build/pc04-tmp/`（已 gitignore）。
/// 集成审查要求：不得写 `/tmp`，只在当前目录内读写。
enum Pc04Temp {
    static let root: URL = {
        // 本文件位于 apps/macos/Tests/LabsAlphaTests/，上三级即 apps/macos
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/pc04-tmp", isDirectory: true)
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
