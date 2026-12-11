import Foundation
import LabsWebsiteCore

/// 读出本机 pi 里可用的模型（`pi --list-models`），给界面做选择。读不到时返回空数组，不抛错。
/// 只调用命令、解析它打印的表格，不读取 pi 的配置或凭据文件。
extension PiAgentRunner: WebsiteAgentModelListing {
    func listModels() async -> [String] {
        guard let binary = try? resolveBinary() else { return [] }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = [binary.deletingLastPathComponent().path, environment["PATH"] ?? "", "/usr/bin", "/bin"]
            .filter { !$0.isEmpty }.joined(separator: ":")
        let output: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = binary
                process.arguments = ["--list-models", "--offline"]
                process.environment = environment
                process.currentDirectoryURL = FileManager.default.temporaryDirectory
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do { try process.run() } catch { continuation.resume(returning: nil); return }
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: killer)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                continuation.resume(returning: process.terminationStatus == 0 ? String(decoding: data.prefix(1_000_000), as: UTF8.self) : nil)
            }
        }
        return output.map(Self.parseModelTable) ?? []
    }

    /// 解析 `provider  model  context …` 表格：跳过表头，返回 `provider/model`，保持原顺序、去重。
    static func parseModelTable(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let columns = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard columns.count >= 2, columns[0] != "provider" else { return nil }
            let id = "\(columns[0])/\(columns[1])"
            guard id.utf8.count <= WebsiteAgentLimits.model,
                  id.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "_.:/-".unicodeScalars.contains($0) }),
                  id.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
            return seen.insert(id).inserted ? id : nil
        }
    }
}
