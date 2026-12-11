import Darwin
import Foundation

public struct FigmaBundleWriter: FigmaBundleWriting {
    public init() {}

    static let pluginFiles = ["manifest.json", "code.js", "ui.html"]
    private static let pluginFolder = "figma-importer"
    private static let invalidCapture = CaptureError.io("抓取记录缺少可导入的图层文件，请重新抓取。")
    private static let instructions = """
        1. 解压此文件。
        2. 在 Figma 桌面端通过“插件 → 开发 → 从 manifest 导入插件”选择 figma-importer/manifest.json。
        3. 打开目标设计文件，运行“Labs Design · 网页图层导入”，选择 figma-import.json，然后导入。
        4. 检查导入报告中的字体与布局差异。导入使用文件中的素材，无需连接 Labs Design 或互联网。

        """

    private struct CaptureFormat: Decodable { let format: String }

    public func writeBundle(captureFolder: URL, to destination: URL) throws {
        do {
            let importURL = captureFolder.appendingPathComponent(CaptureLayout.figmaImportFile)
            let layers: Data
            do {
                layers = try Data(contentsOf: importURL)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                throw Self.invalidCapture
            }
            guard (try? JSONDecoder().decode(CaptureFormat.self, from: layers).format) == "labs-figma-capture/1" else {
                throw Self.invalidCapture
            }

            var zip = ZipWriter()
            try zip.append(path: CaptureLayout.figmaImportFile, data: layers)
            let plugin = try Self.pluginDirectory()
            try zip.append(path: Self.pluginFolder + "/", data: Data())
            for file in Self.pluginFiles {
                try zip.append(path: Self.pluginFolder + "/" + file,
                               data: Data(contentsOf: plugin.appendingPathComponent(file)))
            }
            try zip.append(path: "导入说明.txt", data: Data(Self.instructions.utf8))
            for viewport in CaptureViewport.allCases {
                let screenshot = captureFolder.appendingPathComponent(viewport.screenshotName)
                do {
                    try zip.append(path: viewport.screenshotName, data: Data(contentsOf: screenshot))
                } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                    continue // 单宽度或部分成功的抓取可以没有另一宽度的截图。
                }
            }
            try Self.writeAtomically(zip.finish(), to: destination)
        } catch let error as CaptureError {
            throw error
        } catch {
            throw CaptureError.io("无法导出 Figma 图层包：\(error.localizedDescription)")
        }
    }

    static func pluginDirectory() throws -> URL {
        func directory(in bundle: Bundle) -> URL? {
            guard let root = bundle.resourceURL else { return nil }
            let directory = root.appendingPathComponent("Resources/" + pluginFolder, isDirectory: true)
            return pluginFiles.allSatisfy {
                FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0).path)
            } ? directory : nil
        }
        // 签名应用包内先查嵌套资源；SwiftPM 的 Bundle.module 找不到资源包时会直接中止。
        if let url = Bundle.main.resourceURL?.appendingPathComponent("LabsDesign_LabsWebCapture.bundle"),
           let bundle = Bundle(url: url), let plugin = directory(in: bundle) {
            return plugin
        }
        guard let plugin = directory(in: Bundle.module) else {
            throw CaptureError.io("缺少 Figma 导入插件资源，请重新安装 Labs Design。")
        }
        return plugin
    }

    private static func writeAtomically(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".figma-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary, options: .withoutOverwriting)
        guard rename(temporary.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
