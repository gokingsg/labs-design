import AppKit
import QuartzCore

// 诊断用：仅当环境变量 LABS_HOVER_PROBE=<目录> 时生效，正常启动不做任何事。
// 记录侧栏悬停事件，并自启动起 60 秒内以 60 Hz 采样本窗口侧栏一条竖线的亮度（不需要屏幕录制权限）。
enum HoverProbe {
    static let directory: URL? = ProcessInfo.processInfo.environment["LABS_HOVER_PROBE"].map { URL(fileURLWithPath: $0) }
    private static var start: CFTimeInterval = 0
    private static var timer: Timer?
    private static var lines: [String] = []

    static func hover(_ title: String, _ inside: Bool) {
        guard directory != nil else { return }
        lines.append(String(format: "E %.4f %@ %@", CACurrentMediaTime() - start, title, inside ? "in" : "out"))
    }

    static func begin() {
        guard directory != nil, timer == nil else { return }
        start = CACurrentMediaTime()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in sample() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { finish() }
    }

    private static func sample() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }),
              let view = window.contentView else { return }
        let rect = NSRect(x: 0, y: 0, width: Labs.sidebarWidth, height: view.bounds.height)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        let scale = CGFloat(rep.pixelsWide) / rect.width
        let x = Int(140 * scale)
        var values: [String] = []
        var y = 0
        while y < rep.pixelsHigh {
            if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                values.append(String(Int((0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent) * 255)))
            }
            y += Int(scale)
        }
        let mouse = window.mouseLocationOutsideOfEventStream
        lines.append(String(format: "F %.4f %.0f %.0f ", CACurrentMediaTime() - start, mouse.x, view.bounds.height - mouse.y) + values.joined(separator: ","))
    }

    private static func finish() {
        timer?.invalidate()
        guard let directory else { return }
        try? lines.joined(separator: "\n").write(to: directory.appendingPathComponent("hover.log"), atomically: true, encoding: .utf8)
    }
}

