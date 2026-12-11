import AppKit
import SwiftUI

/// 借用 SwiftUI 滚动容器的原生偏移；不换掉 ScrollView，也不移动鼠标或生成事件。
@MainActor
final class WebsiteBoardScrollDriver {
    weak var probe: NSView?

    func step(_ direction: Int) {
        guard let scroll = probe?.enclosingScrollView else { return }
        let clip = scroll.contentView
        let before = clip.bounds.origin
        let orientation: CGFloat = clip.isFlipped ? 1 : -1
        var proposed = clip.bounds
        proposed.origin.y += CGFloat(direction) * Labs.radiusM * orientation
        let next = clip.constrainBoundsRect(proposed).origin
        guard before != next else { return }
        clip.scroll(to: next)
        scroll.reflectScrolledClipView(clip)
    }
}

struct WebsiteBoardScrollProbe: NSViewRepresentable {
    let driver: WebsiteBoardScrollDriver

    func makeNSView(context: Context) -> NSView {
        let probe = NSView()
        driver.probe = probe
        return probe
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
