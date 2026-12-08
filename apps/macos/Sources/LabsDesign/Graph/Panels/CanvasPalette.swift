import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct CanvasLibraryGroup: Identifiable {
    let id: String
    let title: String
    let ready: [NodeDefinition]
    let waiting: [NodeDefinition]
}

enum CanvasLibrary {
    static let unavailableReason = "当前 Alpha 项目未接入该能力"
    private static let groups = [("io", "输入与输出"), ("m", "功能模块"), ("lab", "真实执行")]

    static func searchKey(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func search(_ query: String) -> [CanvasLibraryGroup] {
        let key = searchKey(query)
        return groups.compactMap { id, title in
            let matches = NodeCatalog.standard.all.filter {
                $0.group == id && !NodeCatalog.isInternal($0.id) &&
                    (key.isEmpty || $0.title.lowercased().contains(key) || $0.id.lowercased().contains(key))
            }
            guard !matches.isEmpty else { return nil }
            return CanvasLibraryGroup(id: id, title: title, ready: matches.filter { $0.executor != .unavailable },
                                      waiting: matches.filter { $0.executor == .unavailable })
        }
    }

    static func templates(_ query: String) -> [GraphTemplate] {
        let key = searchKey(query)
        return GraphTemplates.all.filter { key.isEmpty || $0.name.lowercased().contains(key) }
    }
}

enum CanvasNodeDrag {
    static let type = UTType(exportedAs: "io.insea.labs-design.canvas-node-definition", conformingTo: .data)

    static func provider(_ id: String) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(Data(id.utf8), nil)
            return nil
        }
        return provider
    }

    static func definitionID(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data.flatMap { String(data: $0, encoding: .utf8) })
            }
        }
    }
}

struct CanvasPalette: View {
    @Binding var query: String
    var addNode: (String) -> Void
    var addTemplate: (GraphTemplate) -> Void
    @State private var expanded: [String: Bool] = [:]

    var body: some View {
        let groups = CanvasLibrary.search(query)
        let templates = CanvasLibrary.templates(query)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                LabsSectionHeader("节点库")
                LabsTextField(placeholder: "搜索节点…", text: $query)
                    .accessibilityLabel("搜索节点")
            }.padding(14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            heading(group.title)
                            ForEach(group.ready, id: \.id) { definition in
                                row(definition.title, tip: definition.summary, color: definition.executor == .local ? Labs.muted : Labs.link) {
                                    addNode(definition.id)
                                }.onDrag { CanvasNodeDrag.provider(definition.id) }
                            }
                            if !group.waiting.isEmpty { waiting(group) }
                        }
                    }
                    if !templates.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            heading("流程模板")
                            ForEach(templates) { template in
                                row(template.name, tip: template.summary, color: Labs.ink) { addTemplate(template) }
                            }
                        }
                    }
                    if groups.isEmpty && templates.isEmpty { LabsHint(text: "没有匹配的节点或模板") }
                }.padding(.horizontal, 8).padding(.bottom, Labs.gridGap)
            }
        }.background(Labs.paper)
            .onChange(of: CanvasLibrary.searchKey(query)) { _, _ in expanded.removeAll() }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Labs.groupLabel).foregroundStyle(Labs.muted)
            .padding(.horizontal, 8).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
    }

    private func waiting(_ group: CanvasLibraryGroup) -> some View {
        let isOpen = expanded[group.id] ?? !CanvasLibrary.searchKey(query).isEmpty
        return VStack(alignment: .leading, spacing: 2) {
            Button {
                expanded[group.id] = !isOpen
            } label: {
                Label("未接入 \(group.waiting.count) 项", systemImage: isOpen ? "chevron.down" : "chevron.right")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                    .frame(maxWidth: .infinity, minHeight: Labs.rowHeight, alignment: .leading)
                    .contentShape(Rectangle()).padding(.horizontal, 8)
            }.buttonStyle(LabsPlainPressStyle())
                .accessibilityValue(isOpen ? "已展开" : "已收起")
            if isOpen {
                ForEach(group.waiting, id: \.id) { definition in
                    row(definition.title, tip: [definition.summary, CanvasLibrary.unavailableReason].filter { !$0.isEmpty }.joined(separator: "\n"),
                        color: Labs.quiet, disabled: true) {}
                }
            }
        }
    }

    private func row(_ title: String, tip: String, color: Color, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: Labs.radiusM, height: Labs.radiusM)
                Text(title).font(Labs.body).foregroundStyle(disabled ? Labs.quiet : Labs.ink).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Labs.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(CanvasLibraryRowStyle())
            .disabled(disabled)
            .help(tip)
    }
}

private struct CanvasLibraryRowStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Labs.active : (enabled && hovered ? Labs.subtle : Labs.clear),
                        in: RoundedRectangle(cornerRadius: Labs.radiusS))
            .onHover { hovered = $0 }
    }
}
