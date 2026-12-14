import LabsWebsiteCore
import SwiftUI

struct WebsiteChatSidebar: View {
    @ObservedObject var model: WebsiteCanvasModel
    @ObservedObject var chat: WebsiteDesignChat
    @State private var manual = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                LabsSegmented(items: [false, true], label: { $0 ? "手动调整" : "Pi 对话" }, selection: $manual)
                Spacer()
                if !manual {
                    LabsButton(title: "", symbol: "square.and.pencil", kind: .icon) { chat.reset() }
                        .accessibilityLabel("新对话").help("清空对话，保留网页")
                        .disabled(chat.running || chat.messages.isEmpty)
                }
            }.padding(.horizontal, Labs.radiusL).frame(height: Labs.listRowHeight)
            Divider()
            if manual {
                WebsiteDesignInspector(model: model)
            } else {
                transcript
                composer
            }
        }
        .background(Labs.paper)
        .task { if model.agentModels.isEmpty { await model.loadAgentModels() } }
        .onChange(of: model.project) { _, _ in manual = false }
        .onDisappear { chat.cancel() }
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.nodeInset) {
                    if chat.messages.isEmpty { welcome }
                    ForEach(chat.messages) { message in
                        VStack(alignment: message.user ? .trailing : .leading, spacing: Labs.radiusXS) {
                            if !message.user {
                                Label("Pi", systemImage: "sparkles").foregroundStyle(Labs.ink).font(Labs.bodyMedium)
                            }
                            Text(verbatim: message.text).textSelection(.enabled).font(Labs.body)
                                .foregroundStyle(Labs.ink).fixedSize(horizontal: false, vertical: true)
                                .padding(message.user ? Labs.radiusL : 0)
                                .background(message.user ? Labs.wash : Labs.clear, in: RoundedRectangle(cornerRadius: Labs.radiusL))
                            if !message.note.isEmpty { Text(message.note).font(Labs.micro).foregroundStyle(Labs.muted) }
                        }.frame(maxWidth: .infinity, alignment: message.user ? .trailing : .leading)
                    }
                    if chat.running {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Pi 正在处理…").font(Labs.caption).foregroundStyle(Labs.muted)
                        }
                    } else if let pending = chat.pending {
                        LabsPanel(tinted: true, padding: Labs.radiusL) {
                            Text("将移除「" + pending.names.joined(separator: "」「") + "」及其中的内容。")
                                .font(Labs.body).fixedSize(horizontal: false, vertical: true)
                            HStack {
                                LabsButton(title: "取消") { chat.cancel() }
                                LabsButton(title: "确认移除", kind: .primary) { chat.confirm(model) }
                            }.padding(.top, Labs.radiusM)
                        }
                    } else if let error = chat.failure {
                        Text(error).font(Labs.caption).foregroundStyle(Labs.error).textSelection(.enabled)
                        LabsButton(title: "重试", symbol: "arrow.clockwise") { chat.retry(model) }
                            .disabled(!chat.input.isEmpty || !model.canEdit)
                    } else if chat.canUndo(model) {
                        LabsButton(title: "撤销本次修改", symbol: "arrow.uturn.backward") { chat.undo(model) }
                    }
                    Labs.clear.frame(height: Labs.hairlineWidth).id("end")
                }.padding(Labs.nodeInset).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: chat.running) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.messages.count) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onAppear { if !chat.messages.isEmpty { reader.scrollTo("end", anchor: .bottom) } }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: Labs.radiusL) {
            Image(systemName: "sparkles").font(Labs.siteLead).foregroundStyle(Labs.ink)
                .frame(width: Labs.controlHeight, height: Labs.controlHeight)
                .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            Text("想怎么修改页面？").font(Labs.title).foregroundStyle(Labs.ink)
            Text("直接描述你的想法，修改会同步到左侧预览。也可以点选区块，单独调整。")
                .font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(["让首屏更简洁，突出主按钮", "改成深色背景，增加留白", "精简文案，保留原意"], id: \.self) { text in
                Button {
                    chat.input = text
                    typing = true
                } label: {
                    HStack {
                        Text(text).font(Labs.caption).multilineTextAlignment(.leading)
                        Spacer(minLength: Labs.radiusXS)
                        Image(systemName: "arrow.up.left").font(Labs.micro).foregroundStyle(Labs.muted)
                    }.padding(Labs.radiusL).foregroundStyle(Labs.ink)
                        .background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                }.buttonStyle(.plain)
            }
        }.padding(.top, Labs.radiusL)
    }

    static func modelLabel(_ id: String) -> String {
        id.split(separator: "/").last.map(String.init) ?? "本机默认模型"
    }

    private var modelMenu: some View {
        Menu {
            Picker("模型", selection: $model.agentModel) {
                Text("本机默认模型").tag("")
                if !model.agentModel.isEmpty && !model.agentModels.contains(model.agentModel) {
                    Text(model.agentModel).tag(model.agentModel)
                }
                ForEach(model.agentModels, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            Text(Self.modelLabel(model.agentModel))
                .font(Labs.caption).lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton).controlSize(.small)
        .frame(maxWidth: 128, alignment: .leading)
        .accessibilityLabel("模型")
        .help(model.agentModel.isEmpty ? "本机默认模型" : model.agentModel)
        .disabled(chat.running)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            if let block = model.selectedBlock {
                Toggle("只改「\(block.name)」", isOn: $chat.local)
                    .toggleStyle(.switch).controlSize(.mini).font(Labs.caption).lineLimit(1)
                    .disabled(chat.running || chat.pending != nil)
            }
            VStack(spacing: Labs.radiusM) {
                TextField("告诉 Pi 要改什么…", text: $chat.input, axis: .vertical)
                    .textFieldStyle(.plain).font(Labs.body).lineLimit(2...6).focused($typing)
                HStack(spacing: Labs.radiusXS) {
                    modelMenu
                    Spacer(minLength: Labs.radiusXS)
                    if chat.running {
                        LabsButton(title: "停止", kind: .secondary) { chat.cancel() }
                    } else {
                        LabsButton(title: "发送", symbol: "arrow.up", kind: .primary) { chat.send(model) }
                            .keyboardShortcut(.return, modifiers: .command)
                            .help("发送（⌘ Return）")
                            .disabled(!model.canEdit || model.agentState.isRunning || chat.pending != nil ||
                                      chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .padding(Labs.radiusL)
            .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(typing ? Labs.link : Labs.hairline))
            Text("Pi 将接收页面结构、文案及最近对话。").font(Labs.micro).foregroundStyle(Labs.muted)
        }
        .padding(Labs.radiusL)
        .onChange(of: model.selection.block) { _, id in if id == nil { chat.local = false } }
    }
}
