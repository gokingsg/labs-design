import SwiftUI
import LabsWebsiteCore

/// 画板的逻辑尺寸以 docs/22a 的 CSS 像素为单位，与缩放无关。
struct WebsiteBoardLayout {
    let layout: BlockLayout
    let viewport: Int
    var style: SiteStyle?

    var mobile: Bool { viewport <= 720 }
    var inset: CGFloat { mobile ? 16 : 48 }
    var contentWidth: CGFloat {
        let available = CGFloat(viewport) - 2 * inset
        switch layout.width {
        case .narrow: return min(720, available)
        case .regular: return min(1120, available)
        case .wide: return min(1280, available)
        case .full: return available
        }
    }
    var unit: CGFloat { min(24, max(12, style?.typography?.spacing?.dropFirst().first ?? 16)) }
    var padding: CGFloat {
        switch layout.spacing {
        case .compact: unit * (mobile ? 1.25 : 2)
        case .regular: unit * (mobile ? 2.5 : 4)
        case .spacious: unit * (mobile ? 3.5 : 6)
        }
    }
    var gap: CGFloat {
        switch layout.spacing {
        case .compact: unit * (mobile ? 0.5 : 0.75)
        case .regular: unit * (mobile ? 0.75 : 1)
        case .spacious: unit * (mobile ? 1 : 1.5)
        }
    }
    var mediaGap: CGFloat { gap * (mobile ? 1.5 : 2.5) }
    var splitWidth: CGFloat { (contentWidth - mediaGap) / 2 }
    var alignment: Alignment {
        switch layout.align {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
    var textAlignment: TextAlignment {
        switch layout.align {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    func columns(for display: ItemsDisplay) -> Int {
        let count = min(6, max(1, layout.columns))
        switch display {
        case .list, .faq: return 1
        case .cards, .steps: return mobile ? 1 : count
        case .metrics, .logos, .gallery: return mobile ? min(2, count) : count
        }
    }

    // 编辑器保持 Labs 的中性色板，不把 HTML 的成稿色值冒充为白模效果。
    var dark: Bool { layout.surface == .inverse || layout.surface == .accent }
    var surface: Color {
        switch layout.surface {
        case .plain: Labs.paper
        case .muted: Labs.wash
        case .inverse: Labs.ink
        case .accent: Labs.link
        }
    }
    var ink: Color { dark ? Labs.paper : Labs.ink }
    var secondary: Color { dark ? Labs.paper : Labs.muted }
    var line: Color { dark ? Labs.paper.opacity(0.38) : Labs.hairline }
    var fill: Color { dark ? Labs.paper.opacity(0.20) : Labs.active }
    var strong: Color { dark ? Labs.paper.opacity(0.75) : Labs.quiet }
    var card: Color { dark ? Labs.paper.opacity(0.08) : Labs.paper }
}

/// 在 1440／375 点上排版，报告缩放后的滚动尺寸（含命中区域）。
struct WebsiteScaledBoard: Layout {
    var width: CGFloat
    var zoom: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.init(width: width, height: nil)) ?? .zero
        return CGSize(width: width * zoom, height: size.height * zoom)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .init(width: width, height: nil))
    }
}

struct WebsiteFlowLink: LayoutValueKey { static let defaultValue = false }

/// 横条、连续按钮、非滚动链接共用换行规则。横条链接吸收行内剩余宽度。
struct WebsiteBoardFlow: Layout {
    var gap: CGFloat
    var rowGap: CGFloat
    var align: BlockLayout.Align

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat { sizes.map(\.height).max() ?? 0 }
    }
    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let view = subviews[index]
            let ideal = view.sizeThatFits(.unspecified)
            let size = view.sizeThatFits(.init(width: min(width, ideal.width), height: nil))
            let leadingGap = row.indices.isEmpty ? 0 : gap
            if !row.indices.isEmpty, row.width + leadingGap + size.width > width {
                rows.append(row); row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : gap) + size.width
            row.indices.append(index); row.sizes.append(size)
        }
        if !row.indices.isEmpty { rows.append(row) }
        for r in rows.indices {
            let links = rows[r].indices.indices.filter { subviews[rows[r].indices[$0]][WebsiteFlowLink.self] }
            guard !links.isEmpty, width.isFinite else { continue }
            let extra = max(0, width - rows[r].width) / CGFloat(links.count)
            for i in links {
                let proposed = rows[r].sizes[i].width + extra
                let height = subviews[rows[r].indices[i]].sizeThatFits(.init(width: proposed, height: nil)).height
                rows[r].sizes[i] = CGSize(width: proposed, height: height)
            }
            rows[r].width = width
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + CGFloat(max(0, rows.count - 1)) * rowGap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let free = max(0, bounds.width - row.width)
            var x = bounds.minX + (align == .leading ? 0 : align == .center ? free / 2 : free)
            for (index, size) in zip(row.indices, row.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), anchor: .topLeading,
                                      proposal: .init(width: size.width, height: size.height))
                x += size.width + gap
            }
            y += row.height + rowGap
        }
    }
}
