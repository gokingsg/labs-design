import SwiftUI
import LabsWebsiteCore

struct WebsiteAppearanceControls: View {
    @ObservedObject var model: WebsiteCanvasModel
    private var appearance: WebsiteAppearance { model.draft.appearance ?? WebsiteAppearance() }

    var body: some View {
        DisclosureGroup("全局样式") {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                ColorPicker("强调色", selection: accent, supportsOpacity: false)
                control("主标题", \.titleSize, 32...108, 56)
                control("正文", \.bodySize, 14...24, 16)
                control("基础间距", \.spacing, 10...32, 16)
                Toggle("标题使用衬线字体", isOn: Binding(get: { appearance.serif ?? false },
                                                         set: { put(\.serif, $0 ? true : nil) }))
                LabsButton(title: "恢复风格默认值", fullWidth: true) {
                    var next = model.draft
                    next.appearance = nil
                    model.applyDesign(next)
                }.disabled(model.draft.appearance == nil)
            }.padding(.top, Labs.radiusS)
        }.font(Labs.caption)
    }

    private func control(_ title: String, _ key: WritableKeyPath<WebsiteAppearance, Int?>,
                         _ range: ClosedRange<Int>, _ fallback: Int) -> some View {
        Stepper(value: Binding(get: { appearance[keyPath: key] ?? fallback }, set: { put(key, $0) }), in: range) {
            Text(title + " · " + (appearance[keyPath: key].map { "\($0) px" } ?? "默认"))
        }
    }

    private var accent: Binding<Color> {
        Binding(get: {
            let hex = appearance.accent ?? model.style?.palette?["primary"] ?? model.style?.colors.dropFirst().first ?? ""
            return UInt32(hex.dropFirst(), radix: 16).map(Color.init(hex:)) ?? Labs.link
        }, set: { value in
            guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
            let hex = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                .map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
            put(\.accent, "#" + hex)
        })
    }

    private func put<T>(_ key: WritableKeyPath<WebsiteAppearance, T?>, _ value: T?) {
        var next = model.draft
        var custom = appearance
        custom[keyPath: key] = value
        next.appearance = custom == WebsiteAppearance() ? nil : custom
        model.applyDesign(next)
    }
}
