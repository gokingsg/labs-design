import LabsProjectStore
import SwiftUI

extension Labs {
    // 项目文件浏览区的缩略图统一尺寸，适用于素材和产出。
    static let projectThumbnailWidth: CGFloat = 160
    static let projectThumbnailHeight: CGFloat = 104
}

struct ProjectOutputGroup: View {
    let output: ProjectDetailData.Output
    let root: URL
    @State private var expanded: Bool
    @State private var files: [URL]?
    @State private var error: String?

    init(output: ProjectDetailData.Output, root: URL, expanded: Bool) {
        self.output = output
        self.root = root
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        LabsPanel {
            HStack {
                LabsButton(title: output.name, symbol: expanded ? "chevron.down" : "chevron.right", kind: .quiet) { expanded.toggle() }
                    .accessibilityLabel("\(expanded ? "收起" : "展开") \(output.name)")
                if output.mock { LabsBadge(text: "模拟", tone: .warning) }
                Spacer()
                LabsButton(title: "在访达中显示", symbol: "folder") { ProjectActions.reveal(output.url) }
            }
            if expanded {
                Group {
                    if let error {
                        LabsHint(text: error)
                    } else if let files {
                        if files.isEmpty {
                            LabsHint(text: "这个产出文件夹暂无可预览的图片。")
                        } else {
                            ProjectThumbnailGrid {
                                ForEach(files, id: \.self) { url in
                                    ProjectThumbnail(name: url.deletingPathExtension().lastPathComponent, mock: output.mock, symbol: "photo") {
                                        ProjectDetailData.outputThumbnail(url, in: output, root: root)
                                    }
                                }
                            }
                        }
                    } else { LabsHint(text: "正在读取产出图片…") }
                }.padding(.top, Labs.radiusM)
            }
        }
        .task(id: expanded) {
            guard expanded else { return }
            let output = self.output, root = self.root
            let result = await Task.detached(priority: .utility) { Result { try ProjectDetailData.images(in: output, root: root) } }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let images): files = images; error = nil
            case .failure(let issue): error = issue.localizedDescription
            }
        }
    }
}

struct ProjectAssetGrid: View {
    let assets: ProjectDetailData.Assets

    var body: some View {
        ProjectThumbnailGrid {
            ForEach(assets.records) { record in
                let collection = assets.previewFiles
                ProjectThumbnail(name: record.name, mock: record.mock, symbol: record.kind == .image ? "photo" : "doc") {
                    guard record.kind == .image, let url = try? collection.fileURL(for: record) else { return nil }
                    return ProjectDetailData.thumbnail(url)
                }
            }
        }
    }
}

private struct ProjectThumbnailGrid<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.projectThumbnailWidth, maximum: Labs.projectThumbnailWidth), alignment: .topLeading)],
                  alignment: .leading, spacing: Labs.gridGap) { content }
    }
}

private struct ProjectThumbnail: View {
    let name: String
    let mock: Bool
    let symbol: String
    let load: @Sendable () -> CGImage?
    @State private var image: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    Image(systemName: symbol).font(Labs.title).foregroundStyle(Labs.muted)
                }
            }
            .frame(width: Labs.projectThumbnailWidth, height: Labs.projectThumbnailHeight)
            .background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            HStack(alignment: .firstTextBaseline, spacing: Labs.radiusXS) {
                Text(name).font(Labs.caption).foregroundStyle(Labs.ink).lineLimit(2)
                if mock { LabsBadge(text: "模拟", tone: .warning) }
            }
        }
        .task {
            let load = self.load
            let image = await Task.detached(priority: .utility, operation: load).value
            if !Task.isCancelled { self.image = image }
        }
    }
}
