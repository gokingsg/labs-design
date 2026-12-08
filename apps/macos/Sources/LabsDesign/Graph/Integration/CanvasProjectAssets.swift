import Foundation
import ImageIO
import UniformTypeIdentifiers

struct CanvasProjectAssets: Sendable {
    struct Asset: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let projectID: String
        let mime: String
        let isSample: Bool
        fileprivate let root: URL
        fileprivate let filename: String

        func imageData() throws -> Data {
            let url = root.appendingPathComponent("assets/\(filename)")
            let limit = 15 * 1024 * 1024
            guard CanvasProjectAssets.safe(url, relative: "assets/\(filename)", root: root),
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, let size = info.fileSize, (1...limit).contains(size) else {
                throw CanvasFileError("项目素材文件缺失、越界或大小不受支持。")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= limit,
                  let image = CGImageSourceCreateWithData(data as CFData, nil),
                  let type = CGImageSourceGetType(image), UTType(type as String)?.preferredMIMEType == mime else {
                throw CanvasFileError("项目素材不是有效的图片。")
            }
            return data
        }

        func dataURL() throws -> String { "data:\(mime);base64,\(try imageData().base64EncodedString())" }
    }

    enum Listing: Equatable, Sendable {
        case unavailable
        case noProject
        case available([Asset])
    }

    private struct Manifest: Decodable {
        struct Project: Decodable { let id: String; let mock: Bool? }
        struct Entry: Decodable {
            let id: String; let name: String; let mime: String; let projectId: String?
            let adopted: Bool?; let mock: Bool?
        }
        let projects: [Project]
        let assets: [Entry]?
    }

    let roots: [URL]

    static var live: Self {
        guard !CanvasDataDirectory.isTesting,
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return .init(roots: []) }
        return .init(roots: ["Labs Design Browser", "Labs Design"].map { support.appendingPathComponent($0) })
    }

    func list(projectID: String?, sample: Bool = false) -> Listing {
        guard !roots.isEmpty else { return .unavailable }
        guard let projectID else { return .noProject }
        for root in roots {
            let file = root.appendingPathComponent("workspace.json")
            guard Self.safe(file, relative: "workspace.json", root: root),
                  (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: file),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data), !manifest.projects.isEmpty else { continue }
            // 与 WorkspaceStore 一致：首个有效工作区是当前数据源，不跨两个工作区拼接项目。
            guard let project = manifest.projects.first(where: { $0.id == projectID }) else {
                return sample ? .available([]) : .unavailable
            }
            let extensions = ["image/png": "png", "image/jpeg": "jpg", "image/webp": "webp"]
            var seen = Set<String>()
            return .available((manifest.assets ?? []).compactMap { item in
                guard item.projectId == projectID, item.adopted == true, let ext = extensions[item.mime],
                      item.id.range(of: #"\A[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil,
                      seen.insert(item.id).inserted else { return nil }
                return Asset(id: item.id, name: item.name, projectID: projectID, mime: item.mime,
                             isSample: sample || project.mock == true || item.mock == true,
                             root: root, filename: "\(item.id).\(ext)")
            })
        }
        return .unavailable
    }

    private static func safe(_ url: URL, relative: String, root: URL) -> Bool {
        let expected = root.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(relative)
        return url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path == expected.deletingLastPathComponent().path
            && (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil
    }
}
