import LabsWebsiteCore
import SwiftUI

struct WebsiteProjectImagePicker: View {
    enum Filter: Hashable { case all, group(String), ungrouped }

    @ObservedObject var model: WebsiteCanvasModel
    var choose: (WebsiteCanvasModel.ProjectImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var filter: Filter = .all
    @State private var search = ""

    static func filtered(_ images: [WebsiteCanvasModel.ProjectImage], by filter: Filter, search: String) -> [WebsiteCanvasModel.ProjectImage] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return images.filter { image in
            guard query.isEmpty || image.record.name.localizedStandardContains(query) else { return false }
            switch filter {
            case .all: return true
            case .group(let name): return image.groups.contains(name)
            case .ungrouped: return image.groups.isEmpty
            }
        }
    }

    static func dropReference(_ text: String, images: [WebsiteCanvasModel.ProjectImage]) -> String? {
        guard case .asset(let reference) = WebsiteDragPayload(text), images.contains(where: { $0.reference == reference }) else { return nil }
        return reference
    }

    var body: some View {
        let images = Self.filtered(model.images, by: filter, search: search)
        VStack(alignment: .leading, spacing: 12) {
            LabsSectionHeader("从项目素材选择", subtitle: "仅显示当前项目已登记的图片") {
                LabsButton(title: "取消") { dismiss() }
            }
            HStack {
                TextField("搜索图片名称", text: $search).font(Labs.body).textFieldStyle(.plain)
                    .padding(8).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                Picker("网站分组", selection: $filter) {
                    Text("全部图片").tag(Filter.all)
                    ForEach(model.draft.assetGroups, id: \.self) { Text($0).tag(Filter.group($0)) }
                    Text("未归档").tag(Filter.ungrouped)
                }.font(Labs.body)
            }
            if images.isEmpty {
                LabsHint(text: "没有符合条件的图片。可调整筛选，或先在素材抽屉中导入图片。")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], spacing: 8) {
                        ForEach(images) { image in
                            Button {
                                choose(image)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    WebsiteArtifactImage(url: image.fileURL, maxPixels: 320, label: image.record.name, showsLabelWhenMissing: false)
                                        .frame(maxWidth: .infinity).frame(height: Labs.nodeThumbnailHeight)
                                    Text(image.record.name).font(Labs.caption).foregroundStyle(Labs.ink).lineLimit(1)
                                    if image.record.mock { LabsBadge(text: "模拟素材", tone: .warning) }
                                }.padding(8).background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                            }.buttonStyle(.plain).help(image.record.name)
                        }
                    }
                }
            }
        }
        .padding(Labs.pagePadding).frame(width: 520, height: 440, alignment: .topLeading).background(Labs.paper)
    }
}
