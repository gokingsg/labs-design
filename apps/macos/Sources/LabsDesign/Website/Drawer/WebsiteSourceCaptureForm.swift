import LabsWebCapture
import LabsWebsiteCore
import SwiftUI

/// 开始页与参考面板共用的操作；采集仍由画布模型负责。
@MainActor
enum WebsiteSourceFlow {
    enum CaptureMode { case reference, start }

    static func editingUnavailable(_ model: WebsiteCanvasModel) -> String? {
        if model.project == nil { return "请先选择项目。" }
        if model.readOnly { return "当前项目为只读。" }
        if model.renderState.isRunning { return "正在生成网站，请稍候。" }
        return nil
    }

    static func captureUnavailable(_ model: WebsiteCanvasModel) -> String? {
        if let reason = editingUnavailable(model) { return reason }
        if model.sourceState.isRunning { return "正在采集网页。" }
        return model.canCaptureSources ? nil : "网页来源采集尚未接入。"
    }

    static func normalize(_ input: String) throws -> URL {
        try CaptureURLPolicy.normalize(input)
    }

    @discardableResult
    static func capture(_ url: URL, mode: CaptureMode, model: WebsiteCanvasModel) async -> WebsiteSource? {
        let project = model.project
        guard let source = await model.captureSource(url), model.project == project else { return nil }
        if mode == .start {
            // 采集期间也可能从抽屉添加了区块，绝不静默覆盖。
            if model.draft.blocks.isEmpty, model.canInferWireframe, model.startFromSource(source.record.id) {
                model.drawer = .blocks
            } else {
                showReferences(model)
            }
        }
        return source
    }

    static func showReferences(_ model: WebsiteCanvasModel) {
        if !model.drawerPanels.contains(.references) { model.stage = .content }
        model.drawer = .references
    }

    static func showAssets(_ model: WebsiteCanvasModel) {
        if !model.drawerPanels.contains(.assets) { model.stage = .content }
        model.drawer = .assets
    }

    @discardableResult
    static func useBasicWireframe(_ model: WebsiteCanvasModel) -> Bool {
        var ids = WebsiteIDGenerator.random
        return model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids)))
    }

    static func startBasic(_ model: WebsiteCanvasModel) {
        guard model.canEdit, model.draft.blocks.isEmpty, !model.sourceState.isRunning,
              useBasicWireframe(model) else { return }
        model.stage = .wireframe
        model.drawer = .blocks
    }

    static func startBlank(_ model: WebsiteCanvasModel) {
        guard model.canEdit, model.draft.blocks.isEmpty, !model.sourceState.isRunning else { return }
        if model.stage != .wireframe { model.stage = .wireframe }
        model.drawer = .blocks
    }
}

@MainActor
struct WebsiteSourceCaptureForm: View {
    @ObservedObject var model: WebsiteCanvasModel
    let mode: WebsiteSourceFlow.CaptureMode
    @State private var address = ""
    @State private var inputError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            HStack(spacing: Labs.radiusS) {
                LabsTextField(placeholder: "输入网页地址", text: $address, symbol: "link")
                    .accessibilityLabel("网页地址")
                    .onSubmit(submit)
                LabsButton(title: "采集", kind: .primary, action: submit).fixedSize()
            }
            .disabled(!model.canCaptureSources)
            .onChange(of: address) { inputError = nil }
            .onChange(of: model.project) { address = ""; inputError = nil }

            if let inputError { LabsHint(text: inputError, symbol: "exclamationmark.circle") }
            switch model.sourceState {
            case .running(let step):
                HStack(spacing: Labs.radiusS) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(Self.progressLabel(step)).font(Labs.caption).foregroundStyle(Labs.ink)
                    Spacer(minLength: 0)
                    LabsButton(title: "取消", action: model.cancelSourceCapture)
                }
                .accessibilityElement(children: .contain)
            case .failed(let reason):
                HStack(alignment: .top, spacing: Labs.radiusS) {
                    LabsHint(text: "采集失败：\(reason)", symbol: "exclamationmark.circle")
                    Spacer(minLength: 0)
                    LabsButton(title: "", symbol: "xmark", kind: .icon, action: model.clearSourceFailure)
                        .accessibilityLabel("关闭采集失败提示")
                }
            case .idle:
                EmptyView()
            }
            if !model.sourceState.isRunning, let reason = WebsiteSourceFlow.captureUnavailable(model) {
                LabsHint(text: reason)
            }
        }
    }

    static func progressLabel(_ step: WebsiteSourceProgress) -> String {
        let steps: [WebsiteSourceProgress] = [.loading, .capturing, .extracting, .saving]
        return "\((steps.firstIndex(of: step) ?? 0) + 1)/\(steps.count) · \(step.title)"
    }

    private func submit() {
        guard model.canCaptureSources else { return }
        do {
            let url = try WebsiteSourceFlow.normalize(address)
            inputError = nil
            let project = model.project
            let submitted = address
            Task { @MainActor in
                guard model.project == project else { return }
                if await WebsiteSourceFlow.capture(url, mode: mode, model: model) != nil,
                   model.project == project, address == submitted { address = "" }
            }
        } catch {
            inputError = error.localizedDescription
        }
    }
}
