import SwiftUI
import LabsWebsiteCore

struct WebsiteBoardItem: View {
    @ObservedObject var model: WebsiteCanvasModel
    let item: LabsWebsiteCore.ElementItem
    let display: ItemsDisplay
    let index: Int
    let width: CGFloat
    let geometry: WebsiteBoardLayout
    @State private var expanded = false

    private var wireframe: Bool { model.stage == .wireframe }
    private var asset: WebsiteCanvasModel.ProjectImage? { wireframe ? nil : model.image(for: item.asset) }
    private var hasCopy: Bool { [item.title, item.text, item.meta].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    private var placeholder: Bool { wireframe || (!hasCopy && asset == nil) }
    private var mediaPlaceholder: Bool { placeholder && [.gallery, .logos, .list, .cards].contains(display) }
    private var hasMedia: Bool { asset != nil || mediaPlaceholder }

    var body: some View {
        switch display {
        case .list: list
        case .logos:
            VStack(spacing: 8) {
                if hasMedia { media(.logo, width: width) }
                if !placeholder && hasCopy { copy(width: width) }
            }.frame(width: width)
        case .gallery:
            VStack(spacing: 8) {
                if hasMedia { media(.gallery, width: width) }
                if !placeholder && hasCopy { copy(width: width) }
            }.frame(width: width)
        case .faq: framed { faq(width: innerWidth) }
        case .cards, .metrics, .steps:
            framed {
                VStack(spacing: 8) {
                    if display == .steps {
                        line(String(format: "%02d", index + 1), font: Labs.siteEyebrow, width: innerWidth, secondary: true)
                    }
                    if hasMedia { media(.natural, width: innerWidth) }
                    copy(width: innerWidth)
                }
            }
        }
    }

    private var innerWidth: CGFloat { max(0, width - 2 * geometry.unit) }

    private func framed<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().frame(width: innerWidth).padding(geometry.unit)
            .background(geometry.card, in: RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay { RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(geometry.line, lineWidth: 1) }
    }

    @ViewBuilder private var list: some View {
        let sideBySide = !geometry.mobile && hasMedia && (hasCopy || placeholder)
        let imageWidth = sideBySide ? (width - geometry.gap) / 3 : width
        Group {
            if sideBySide {
                HStack(alignment: .top, spacing: geometry.gap) {
                    media(.natural, width: imageWidth)
                    copy(width: 2 * imageWidth)
                }
            } else {
                VStack(spacing: geometry.gap) {
                    if hasMedia { media(.natural, width: width) }
                    if hasCopy || placeholder { copy(width: width) }
                }
            }
        }
        .padding(.top, geometry.unit).frame(width: width)
        .overlay(alignment: .top) { geometry.line.frame(height: 1) }
    }

    private func media(_ mode: WebsiteBoardMedia.Mode, width: CGFloat) -> some View {
        WebsiteBoardMedia(reference: asset, alt: wireframe ? "" : item.alt, mode: mode, width: width, geometry: geometry)
    }

    private func copy(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            if display == .metrics {
                if placeholder { bars([0.44], width: width, tall: true) }
                else { line(item.meta, font: Labs.siteHeading("h2", mobile: geometry.mobile).monospacedDigit(), width: width) }
            }
            if display == .steps {
                if placeholder { bars([0.35], width: width) }
                else { line(item.meta, font: Labs.siteSmall, width: width, secondary: true) }
            }
            if placeholder {
                bars([0.56], width: width, tall: true)
                if display != .metrics { bars([0.86, 0.65], width: width) }
            } else {
                line(item.title, font: Labs.siteHeading("h3", mobile: geometry.mobile), width: width, underlined: !item.href.isEmpty)
                line(item.text, font: Labs.siteBody, width: width, secondary: true)
                if display != .metrics && display != .steps { line(item.meta, font: Labs.siteSmall, width: width, secondary: true) }
            }
        }.frame(width: width)
    }

    private func faq(width: CGFloat) -> some View {
        let title = nonempty(item.title)
        let answer = nonempty(item.text)
        let meta = nonempty(item.meta)
        let summary = title ?? answer ?? meta ?? nonempty(item.alt) ?? "详情"
        let canExpand = !wireframe && (asset != nil || (title != nil && answer != nil) ||
            ((title != nil || answer != nil) && meta != nil) || !item.href.isEmpty)
        return VStack(spacing: 8) {
            HStack(spacing: Labs.radiusM) {
                if placeholder { bars([0.38], width: max(0, width - Labs.controlHeight)) }
                else { line(summary, font: Labs.siteStrong, width: max(0, width - Labs.controlHeight)) }
                Spacer(minLength: 0)
                if canExpand {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "minus" : "plus").font(Labs.body).foregroundStyle(geometry.secondary)
                    }.buttonStyle(LabsPlainPressStyle()).accessibilityLabel(expanded ? "收起答案" : "展开答案")
                } else if placeholder {
                    Image(systemName: "plus").font(Labs.body).foregroundStyle(geometry.secondary)
                }
            }
            if expanded && canExpand {
                if asset != nil { media(.natural, width: width) }
                if title != nil, let answer { line(answer, font: Labs.siteBody, width: width, secondary: true) }
                if (title != nil || answer != nil), let meta { line(meta, font: Labs.siteSmall, width: width, secondary: true) }
                if !item.href.isEmpty { line("查看详情", font: Labs.siteBody, width: width, underlined: true) }
            }
        }
    }

    private func nonempty(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private func bars(_ fractions: [CGFloat], width: CGFloat, tall: Bool = false) -> some View {
        WebsiteBoardBars(widths: fractions.map { $0 * width }, thickness: tall ? Labs.radiusM : Labs.radiusXS,
                         tone: tall ? geometry.strong : geometry.fill, align: geometry.layout.align)
            .frame(width: width, alignment: geometry.alignment)
    }

    @ViewBuilder private func line(_ string: String, font: Font, width: CGFloat, secondary: Bool = false, underlined: Bool = false) -> some View {
        if !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(string).underline(underlined).font(font).foregroundStyle(secondary ? geometry.secondary : geometry.ink)
                .multilineTextAlignment(geometry.textAlignment).fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: geometry.alignment)
        }
    }
}
