import AppKit

/// 内置 Figma 插件在应用包里（`.app/Contents/Resources/…`），访达把应用包当成一个文件，
/// Figma 的「从 manifest 导入」也难以进入包内，所以先拷到用户看得见的文件夹再定位（打包验收发现，2026-12-11）。
/// 每次都用当前应用自带的版本覆盖，Figma 按路径读开发插件，应用升级后插件随之更新。
enum CapturePluginInstaller {
    static let files = ["manifest.json", "code.js", "ui.html"]
    static let folderName = "Figma 插件"

    /// 正式环境放在「文稿/Labs Design/Figma 插件」，与新建项目的默认位置相同；测试进程为 nil。
    static var liveDestination: URL? {
        ProjectLibrary.Locations.live?.defaultParent.appendingPathComponent(folderName, isDirectory: true)
    }

    /// 返回拷贝后的 manifest.json。先写同级临时目录再整体替换，不留半套文件。
    @discardableResult
    static func install(from source: URL, to destination: URL) throws -> URL {
        let manager = FileManager.default
        for name in files where !manager.isReadableFile(atPath: source.appendingPathComponent(name).path) {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "内置插件缺少 \(name)，请重新安装 Labs Design。"])
        }
        let parent = destination.deletingLastPathComponent()
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".figma-plugin-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        for name in files {
            try manager.copyItem(at: source.appendingPathComponent(name), to: staging.appendingPathComponent(name))
        }
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: destination)
        }
        return destination.appendingPathComponent("manifest.json")
    }

    /// 拷贝并在访达中选中 manifest.json；返回给用户看的错误文案，成功为 nil。
    @MainActor static func reveal(source: URL, destination: URL? = liveDestination) -> String? {
        guard let destination else {
            NSWorkspace.shared.activateFileViewerSelecting([source])
            return nil
        }
        do {
            let manifest = try install(from: source, to: destination)
            NSWorkspace.shared.activateFileViewerSelecting([manifest])
            return nil
        } catch {
            return "无法复制插件：\(error.localizedDescription)"
        }
    }
}
