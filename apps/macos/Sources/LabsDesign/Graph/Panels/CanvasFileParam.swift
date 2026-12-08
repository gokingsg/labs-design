import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct CanvasFileParam: View {
    let model: CanvasPageModel
    let node: GraphNode
    let spec: ParamSpec
    @State private var picking = false
    @State private var loading = false

    private static let maxImages = 6
    private nonisolated static let maxBytes = 15 * 1024 * 1024
    private var images: [JSONValue] { node.data.params["images"]?.arrayValue ?? [] }
    private var hasFile: Bool { !(node.data.params["value"]?.stringValue ?? "").isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabsButton(title: loading ? "正在读取文件" : "本机文件", symbol: "folder") { picking = true }
                .disabled(loading || (spec.multi && images.count >= Self.maxImages))
            if spec.accept == "image/*" {
                LabsButton(title: "从项目素材选择", kind: .quiet) {}.disabled(true)
                    .help("项目素材待接入：工作台暂未绑定 Labs 项目")
            }
            if spec.multi && !images.isEmpty {
                Text("已添加 \(images.count) / \(Self.maxImages) 张图像").font(Labs.caption).foregroundStyle(Labs.muted)
                ForEach(images.indices, id: \.self) { index in
                    LabsButton(title: "移除图像 \(index + 1)", symbol: "xmark", kind: .quiet) {
                        updateImages { if $0.indices.contains(index) { $0.remove(at: index) } }
                    }.disabled(loading)
                }
            } else if hasFile && !spec.multi {
                Text(node.data.params["fileName"]?.stringValue ?? "已添加文件").font(Labs.caption)
                LabsButton(title: "移除文件", symbol: "xmark", kind: .quiet) {
                    model.updateParams(node.id, patch: ["value": .null, "fileName": .null])
                }.disabled(loading)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: spec.accept == "image/*" ? [.image] : [.data],
                      allowsMultipleSelection: spec.multi, onCompletion: load)
    }

    private func updateImages(_ update: (inout [JSONValue]) -> Void) {
        guard let current = model.document.nodes.first(where: { $0.id == node.id }) else { return }
        var images = current.data.params["images"]?.arrayValue ?? []
        update(&images)
        model.updateParams(node.id, patch: ["images": .array(images), "value": .null])
    }

    private func load(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            model.showNotice("无法选择本机文件。")
        case .success(let urls):
            let chosen = Array(urls.prefix(spec.multi ? max(0, Self.maxImages - images.count) : 1))
            guard let first = chosen.first else { return }
            loading = true
            Task {
                defer { loading = false }
                do {
                    let values = try await Task.detached { try chosen.map(Self.readFile) }.value
                    if spec.multi {
                        updateImages { $0.append(contentsOf: values.prefix(max(0, Self.maxImages - $0.count))) }
                    } else if let value = values.first {
                        model.updateParams(node.id, patch: ["value": value, "fileName": .string(first.lastPathComponent)])
                    }
                } catch {
                    model.showNotice("未能读取所选文件。请确认文件可读，且每个文件不超过 15 MB。")
                }
            }
        }
    }

    private nonisolated static func readFile(_ url: URL) throws -> JSONValue {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey])
        guard attributes.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
        let mime = attributes.contentType?.preferredMIMEType ?? "application/octet-stream"
        return .string("data:\(mime);base64,\(data.base64EncodedString())")
    }
}
