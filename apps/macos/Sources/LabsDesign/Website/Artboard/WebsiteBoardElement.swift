import ImageIO
import SwiftUI
import LabsWebsiteCore

@MainActor
struct WebsiteBoardElement: View {
    @ObservedObject var model: WebsiteCanvasModel
    let blockID: String
    let element: BlockElement
    let geometry: WebsiteBoardLayout
    let width: CGFloat

    private var wireframe: Bool { model.stage == .wireframe }
    private var showText: Bool { !wireframe && !element.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var selection: WebsiteSelection { .init(block: blockID, element: element.id) }

    var body: some View {
        if element.kind == .image {
            WebsiteBoardHit(model: model, selection: selection, title: element.kind.title,
                            target: .image(block: blockID, element: element.id)) { content }
        } else if [.eyebrow, .heading, .text, .button].contains(element.kind) {
            // 接收来源文案（docs/22 §7.4）。
            WebsiteBoardHit(model: model, selection: selection, title: element.kind.title,
                            target: .text(block: blockID, element: element.id)) { content }
        } else {
            WebsiteBoardHit(model: model, selection: selection, title: element.kind.title) { content }
        }
    }

    @ViewBuilder private var content: some View {
        switch element.kind {
        case .eyebrow, .heading, .text: copy
        case .button: button
        case .image: WebsiteBoardMedia(reference: wireframe ? nil : model.image(for: element.asset),
                                        alt: element.alt, mode: .natural, width: width, geometry: geometry)
        case .items: items
        case .links: links
        case .divider: geometry.line.frame(width: width, height: 1)
        }
    }

    private var copyFont: Font {
        switch element.kind {
        case .heading:
            let level = geometry.layout.arrangement == .bar ? "h3" : element.variant
            return Labs.siteHeading(level, mobile: geometry.mobile)
        case .eyebrow: return Labs.siteEyebrow
        default:
            switch element.variant {
            case "lead": return Labs.siteLead
            case "quote": return Labs.siteQuote(mobile: geometry.mobile)
            case "small": return Labs.siteSmall
            default: return Labs.siteBody
            }
        }
    }

    @ViewBuilder private var copy: some View {
        if showText {
            Text(element.text).font(copyFont)
                .foregroundStyle(element.kind == .heading ? geometry.ink : geometry.secondary)
                .multilineTextAlignment(geometry.textAlignment).fixedSize(horizontal: false, vertical: true)
        } else {
            switch element.kind {
            case .heading:
                let isBrand = geometry.layout.arrangement == .bar
                let large = element.variant == "h1" && !isBrand
                WebsiteBoardBars(widths: isBrand ? [76] : [min(width * 0.78, large ? 390 : 270)] + (large ? [min(width * 0.54, 275)] : []),
                                 thickness: large ? Labs.radiusXL : Labs.radiusL, tone: geometry.strong, align: geometry.layout.align)
            case .eyebrow:
                WebsiteBoardBars(widths: [min(width, 96)], thickness: Labs.radiusS, tone: geometry.strong, align: geometry.layout.align)
            default:
                let compact = element.variant == "small" || geometry.layout.arrangement == .bar
                WebsiteBoardBars(widths: compact ? [min(width * 0.7, 170)] : [min(width * 0.9, 580), min(width * 0.72, 440)],
                                 thickness: element.variant == "quote" ? Labs.radiusL : Labs.radiusS,
                                 tone: geometry.fill, align: geometry.layout.align)
            }
        }
    }

    private var button: some View {
        let primary = element.variant == "primary"
        let link = element.variant == "link"
        let fill = primary ? (showText ? geometry.ink : geometry.strong) : Labs.clear
        return Group {
            if showText {
                Text(element.text).underline(link).font(Labs.siteButton)
                    .foregroundStyle(primary ? geometry.surface : geometry.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else if link {
                geometry.strong.frame(width: 52, height: Labs.radiusXS)
            } else { Labs.clear.frame(width: 48, height: Labs.radiusS) }
        }
        .padding(.vertical, 8).padding(.horizontal, link ? 8 : geometry.mobile ? 14 : 18)
        .frame(minHeight: 44)
        .background(fill, in: Capsule())
        .overlay { if !primary && !link { Capsule().strokeBorder(geometry.strong, lineWidth: 1) } }
    }

    @ViewBuilder private var links: some View {
        if geometry.mobile && geometry.layout.arrangement == .bar {
            ViewThatFits(in: .horizontal) {
                linkRow.frame(maxWidth: .infinity, alignment: geometry.alignment)
                ScrollView(.horizontal) { linkRow }.scrollIndicators(.hidden)
            }
        } else {
            WebsiteBoardFlow(gap: geometry.layout.arrangement == .bar ? 28 : 16, rowGap: 8, align: geometry.layout.align) { linkEntries }
        }
    }

    private var linkRow: some View {
        HStack(spacing: 28) { linkEntries }.fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private var linkEntries: some View {
        if element.items.isEmpty {
            WebsiteBoardBars(widths: [52], thickness: Labs.radiusS, tone: geometry.fill, align: geometry.layout.align)
        } else {
            ForEach(element.items) { item in
                WebsiteBoardHit(model: model, selection: .init(block: blockID, element: element.id, item: item.id), title: "链接",
                                target: .item(block: blockID, element: element.id, item: item.id)) {
                    Group {
                        if !wireframe && !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(item.title).font(Labs.siteLink).foregroundStyle(geometry.ink)
                        } else {
                            WebsiteBoardBars(widths: [52], thickness: Labs.radiusS, tone: geometry.fill, align: geometry.layout.align)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }
    }

    private var items: some View {
        let display = element.display ?? .cards
        let count = geometry.columns(for: display)
        let gap = display == .faq ? 8 : geometry.gap
        let cellWidth = max(0, (width - CGFloat(count - 1) * gap) / CGFloat(count))
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellWidth), spacing: gap, alignment: .top), count: count), spacing: gap) {
            if element.items.isEmpty {
                Text("空条目组").font(Labs.caption).foregroundStyle(geometry.secondary)
            }
            ForEach(Array(element.items.enumerated()), id: \.element.id) { index, item in
                WebsiteBoardHit(model: model, selection: .init(block: blockID, element: element.id, item: item.id), title: "条目 \(index + 1)",
                                target: .item(block: blockID, element: element.id, item: item.id)) {
                    WebsiteBoardItem(model: model, item: item, display: display, index: index, width: cellWidth, geometry: geometry)
                }
            }
        }.frame(width: width)
    }
}

struct WebsiteBoardHit<Content: View>: View {
    @ObservedObject var model: WebsiteCanvasModel
    var selection: WebsiteSelection
    var title: String
    var target: WebsiteCanvasDrop.Target? = nil
    @ViewBuilder var content: Content
    @State private var hover = false
    @State private var over = false

    var body: some View {
        Group {
            if let target, model.canEdit {
                decorated.onDrop(of: [.plainText], isTargeted: $over) { providers in
                    let model = model
                    return WebsiteCanvasDrag.receive(providers, type: .plainText, model: model) {
                        WebsiteCanvasDrop.apply($0, to: target, model: model)
                    }
                }
            } else { decorated }
        }
    }

    private var decorated: some View {
        let active = model.selection == selection || over
        return content.contentShape(Rectangle())
            .onTapGesture { model.select(block: selection.block, element: selection.element, item: selection.item) }
            .onHover { hover = $0 }
            .overlay {
                if active || hover {
                    RoundedRectangle(cornerRadius: Labs.radiusXS)
                        .strokeBorder(active ? Labs.link : Labs.quiet, lineWidth: (active ? 2 : 1) / model.zoom)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityAction { model.select(block: selection.block, element: selection.element, item: selection.item) }
    }
}

struct WebsiteBoardBars: View {
    let widths: [CGFloat]
    let thickness: CGFloat
    let tone: Color
    let align: BlockLayout.Align

    var body: some View {
        VStack(alignment: align == .leading ? .leading : align == .trailing ? .trailing : .center, spacing: Labs.radiusM) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                RoundedRectangle(cornerRadius: Labs.radiusXS).fill(tone).frame(width: max(0, width), height: thickness)
            }
        }.accessibilityHidden(true)
    }
}

struct WebsiteBoardMedia: View {
    enum Mode { case natural, gallery, logo }
    let reference: WebsiteCanvasModel.ProjectImage?
    var alt: String
    var mode: Mode
    var width: CGFloat
    var geometry: WebsiteBoardLayout
    @State private var image: CGImage?

    var body: some View {
        let ratio = Double(max(1, reference?.record.width ?? 16)) / Double(max(1, reference?.record.height ?? 10))
        let height = mode == .logo ? 64 : width / (mode == .gallery ? (4.0 / 3.0) : ratio)
        RoundedRectangle(cornerRadius: Labs.radiusL).fill(geometry.fill)
            .frame(width: width, height: height)
            .overlay {
                if let image {
                    let inset = mode == .logo ? Labs.radiusM : 0
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: mode == .gallery ? .fill : .fit)
                        .frame(width: max(0, width - 2 * inset), height: height - 2 * inset)
                } else {
                    Image(systemName: "photo").font(Labs.canvasRailIcon).foregroundStyle(geometry.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .accessibilityLabel(alt.isEmpty ? "图片" : alt)
            .task(id: reference?.fileURL) {
                image = nil
                guard let url = reference?.fileURL else { return }
                let decoded = await Task.detached(priority: .utility) { Self.thumbnail(url) }.value
                if !Task.isCancelled { image = decoded }
            }
    }

    nonisolated private static func thumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 720
        ] as CFDictionary)
    }
}
