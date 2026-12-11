import AppKit
import LabsWebsiteCore
import SwiftUI
import UniformTypeIdentifiers

/// 离屏快照可重现投放态；实际拖入由 SwiftUI 的目标绑定驱动。
private struct WebsiteArchiveHighlightKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var websiteArchiveDropHighlighted: Bool {
        get { self[WebsiteArchiveHighlightKey.self] }
        set { self[WebsiteArchiveHighlightKey.self] = newValue }
    }
}

@MainActor
struct WebsiteProjectImagesPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @ObservedObject var actions: WebsiteArchiveActions
    @Environment(\.websiteArchiveDropHighlighted) private var snapshotTargeted
    @State private var targeted = false
    @State private var collapsed: Set<WebsiteAssetArchive.Bucket> = []
    @State private var preferredGroup: String?
    @State private var dialog: GroupDialog?
    @State private var name = ""
    @State private var selectingFiles = false
    @State private var pickerProject: WebsiteProject?
    @State private var pickerGroup: String?
    @State private var localNotice: String?

    private enum GroupDialog: Equatable { case create, rename(String), remove(String) }

    private var editable: Bool { model.canEdit && !actions.busy }
    private var groups: [String] { model.draft.assetGroups }
    private var activeGroup: String? {
        if let preferredGroup, groups.contains(preferredGroup), !collapsed.contains(.group(preferredGroup)) { return preferredGroup }
        return groups.first { !collapsed.contains(.group($0)) }
    }

    var body: some View {
        let panel = VStack(alignment: .leading, spacing: Labs.radiusM) {
            WebsiteDrawerHeading(title: "项目图片")
            HStack {
                LabsButton(title: "添加图片", symbol: "plus") {
                    pickerProject = model.project
                    pickerGroup = activeGroup
                    selectingFiles = true
                }
                LabsButton(title: "新建分组", symbol: "folder.badge.plus") { name = ""; dialog = .create }
                    .disabled(groups.count >= WebsiteLimits.assetGroups)
            }
            .disabled(!editable)
            if model.readOnly { LabsHint(text: "此项目为只读，不能添加或归档素材。") }
            else if actions.busy { LabsHint(text: "正在处理素材…") }
            else if targeted || snapshotTargeted {
                LabsHint(text: "松开即可添加图片到「\(activeGroup ?? "未归档")」。")
            } else {
                LabsHint(text: "将图片拖入分组，或拖到项目图片区添加到「\(activeGroup ?? "未归档")」。")
            }
            if let message = localNotice ?? actions.notice(for: model.project) { LabsHint(text: message) }
            section(.used)
            ForEach(groups, id: \.self) { section(.group($0)) }
            section(.unfiled)
        }
        Group {
            if editable {
                panel.frame(maxWidth: .infinity, alignment: .leading).background(Labs.paper)
                    .onDrop(of: [.fileURL], isTargeted: $targeted) { accept($0, into: activeGroup) }
                    .overlay { Rectangle().strokeBorder(Labs.link, lineWidth: Labs.hairlineWidth * 2)
                        .opacity(targeted || snapshotTargeted ? 1 : 0).allowsHitTesting(false) }
            } else { panel }
        }
        .fileImporter(isPresented: $selectingFiles, allowedContentTypes: WebsiteAssetArchive.imageTypes, allowsMultipleSelection: true) { result in
            guard editable, pickerProject == model.project else { return }
            localNotice = nil
            switch result {
            case .success(let files): actions.importFiles(files, group: pickerGroup, model: model)
            case .failure: localNotice = "无法读取所选图片，请重试。"
            }
        }
        .alert(dialogTitle, isPresented: Binding(get: { dialog != nil }, set: { if !$0 { dialog = nil } }), presenting: dialog) { entry in
            if case .remove = entry {
                Button("删除分组", role: .destructive) { submit(entry) }
            } else {
                TextField("分组名称", text: $name)
                Button("确认") { submit(entry) }.disabled(WebsiteAssetArchive.groupName(name) == nil)
            }
            Button("取消", role: .cancel) {}
        } message: { entry in
            switch entry {
            case .create: Text("分组名称最多 \(WebsiteLimits.assetGroupNameLength) 个字。")
            case .rename: Text("将同步更新该组内图片的标签。若名称已存在，将合并到该组。")
            case .remove: Text("只移除该分组及其标签，不删除图片。")
            }
        }
    }

    private var dialogTitle: String {
        switch dialog {
        case .create: "新建分组"
        case .rename(let group): "重命名「\(group)」"
        case .remove(let group): "删除「\(group)」？"
        case nil: "素材分组"
        }
    }

    private func submit(_ entry: GroupDialog) {
        guard editable else { return }
        localNotice = nil
        switch entry {
        case .create:
            guard let target = WebsiteAssetArchive.groupName(name) else { return }
            guard !groups.contains(target) else { localNotice = "已存在同名分组。"; return }
            if model.addAssetGroup(target) { activate(target) }
        case .rename(let group):
            guard let target = WebsiteAssetArchive.groupName(name), target != group else { return }
            if model.renameAssetGroup(group, to: target) { collapsed.remove(.group(group)); activate(target) }
        case .remove(let group):
            if model.removeAssetGroup(group) { collapsed.remove(.group(group)) }
        }
    }

    private func activate(_ group: String) {
        collapsed.remove(.group(group))
        preferredGroup = group
    }

    @ViewBuilder private func section(_ bucket: WebsiteAssetArchive.Bucket) -> some View {
        let images = WebsiteAssetArchive.images(model.images, in: bucket, draft: model.draft)
        if editable, case .group(let group) = bucket {
            WebsiteAssetGroupDrop(accept: { accept($0, into: group) }) { groupContent(bucket, images: images) }
        } else if editable, bucket == .unfiled {
            WebsiteAssetGroupDrop(accept: { accept($0, into: nil) }) { groupContent(bucket, images: images) }
        } else {
            groupContent(bucket, images: images)
        }
    }

    private func groupContent(_ bucket: WebsiteAssetArchive.Bucket, images: [WebsiteCanvasModel.ProjectImage]) -> some View {
        let open = !collapsed.contains(bucket)
        return VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack(spacing: Labs.radiusM) {
                Button {
                    if open { collapsed.insert(bucket) }
                    else {
                        collapsed.remove(bucket)
                        if case .group(let group) = bucket { preferredGroup = group }
                    }
                } label: {
                    HStack {
                        Image(systemName: open ? "chevron.down" : "chevron.right").font(Labs.micro)
                        Text(bucket.title).font(Labs.bodyMedium).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(images.count)").font(Labs.caption).foregroundStyle(Labs.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(LabsPlainPressStyle())
                .accessibilityValue(open ? "已展开" : "已折叠")
                if editable, case .group(let group) = bucket { groupMenu(group) }
            }
            if open {
                if images.isEmpty { Text("暂无图片").font(Labs.caption).foregroundStyle(Labs.muted) }
                else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Labs.radiusS), count: 3), spacing: Labs.radiusM) {
                        ForEach(images) { image in tile(image, bucket: bucket) }
                    }
                }
            }
        }
        .modifier(WebsiteDrawerRow())
        .foregroundStyle(Labs.ink)
    }

    private func groupMenu(_ group: String) -> some View {
        Menu {
            Button("重命名") { name = group; dialog = .rename(group) }
            Button("上移") { reorder(group, offset: -1) }.disabled(group == groups.first)
            Button("下移") { reorder(group, offset: 1) }.disabled(group == groups.last)
            Button("删除分组", role: .destructive) { dialog = .remove(group) }
        } label: { Image(systemName: "ellipsis").font(Labs.body) }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("管理\(group)分组")
    }

    private func reorder(_ group: String, offset: Int) {
        var next = groups
        guard editable, let index = next.firstIndex(of: group), next.indices.contains(index + offset) else { return }
        next.swapAt(index, index + offset)
        model.setAssetGroups(next)
    }

    private func tile(_ image: WebsiteCanvasModel.ProjectImage, bucket: WebsiteAssetArchive.Bucket) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            WebsiteThumbnail(url: image.fileURL, fingerprint: image.record.sha256)
                .frame(height: Labs.canvasTileHeight - Labs.radiusXL)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
            Text(image.record.name).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
            if image.record.mock { Text("示例").font(Labs.micro).foregroundStyle(Labs.warning) }
        }
        .contentShape(Rectangle())
        .help(image.record.name)
        .onDrag { WebsiteDrawerDrag.provider(.asset(image.reference)) }
        .contextMenu {
            if editable {
                Menu("移到分组") {
                    ForEach(groups, id: \.self) { group in Button(group) { move(image, into: group) } }
                }.disabled(groups.isEmpty)
                if !image.groups.isEmpty {
                    Button("移出分组") {
                        if case .group(let name) = bucket { move(image, into: nil, removing: name) }
                        else { move(image, into: nil) }
                    }
                }
            }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([image.fileURL]) }
        }
    }

    private func move(_ image: WebsiteCanvasModel.ProjectImage, into group: String?, removing: String? = nil) {
        localNotice = nil
        let id = image.id
        actions.perform(in: model) { archive in
            do { try archive.move(id: id, to: group, removing: removing); return nil }
            catch { return error.localizedDescription }
        }
    }

    private func accept(_ providers: [NSItemProvider], into group: String?) -> Bool {
        guard editable, !providers.isEmpty else { return false }
        let project = model.project
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileProviders.isEmpty {
            // 拖放回调内立即请求文件 URL；成功后统一刷新，并报告部分失败。
            let requests = fileProviders.map { provider in
                AsyncStream<URL?> { stream in
                    _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                        stream.yield(data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
                        stream.finish()
                    }
                }
            }
            Task { @MainActor in
                var files: [URL] = []
                for request in requests { for await url in request { if let url { files.append(url) } } }
                guard editable, project == model.project, group.map(groups.contains) ?? true else { return }
                localNotice = nil
                actions.importFiles(files, failures: requests.count - files.count, group: group, model: model)
            }
            return true
        }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.asset.identifier) }) else { return false }
        WebsiteDrawerDrag.read(provider, type: WebsiteDrawerDrag.asset) { value in
            guard editable, project == model.project, group.map(groups.contains) ?? true,
                  case .asset(let reference) = WebsiteDragPayload(value), let image = model.image(for: reference) else { return }
            move(image, into: group)
        }
        return true
    }
}

private struct WebsiteAssetGroupDrop<Content: View>: View {
    let accept: ([NSItemProvider]) -> Bool
    @ViewBuilder let content: () -> Content
    @State private var targeted = false

    var body: some View {
        content()
            .onDrop(of: [.fileURL, WebsiteDrawerDrag.asset], isTargeted: $targeted, perform: accept)
            .overlay {
                RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.link, lineWidth: Labs.hairlineWidth * 2)
                    .opacity(targeted ? 1 : 0).allowsHitTesting(false)
            }
    }
}
