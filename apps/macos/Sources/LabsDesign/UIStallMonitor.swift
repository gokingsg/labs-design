import Foundation
import OSLog

/// 只在应用活跃时检测主队列响应。每次停顿最多记录开始、恢复两条系统日志。
final class UIStallMonitor: @unchecked Sendable {
    static let shared = UIStallMonitor()
    private let log = Logger(subsystem: "LabsDesign", category: "UIStall")
    private let queue = DispatchQueue(label: "LabsDesign.UIStall", qos: .utility)
    // 以下状态仅由 queue 读写。任意时刻最多排队一次探测。
    private var timer: DispatchSourceTimer?
    private var pending: DispatchTime?
    private var reported = false
    private var page = "启动"

    static func label(_ route: Route) -> String {
        switch route {
        case .project: "项目详情"
        case .projects: "我的项目"
        case .documents: "文档"
        case .assets: "素材"
        case .styles: "风格"
        case .inspiration: "灵感"
        case .elements: "元素"
        case .calendar: "工作日历"
        case .tasks: "任务记录"
        case .account: "账号"
        case .styleguide: "界面规范"
        case .canvas: "专业画布"
        case .apps: "应用库"
        case .website: "网站画布"
        case .capture: "网页抓取"
        }
    }

    func show(_ route: Route) {
        let label = Self.label(route)
        queue.async { self.page = label }
    }

    func setActive(_ active: Bool) {
        queue.async { [self] in
            if !active {
                self.timer?.cancel()
                self.timer = nil
                self.pending = nil
                self.reported = false
                return
            }
            guard self.timer == nil else { return }
            let source = DispatchSource.makeTimerSource(queue: self.queue)
            source.schedule(deadline: .now(), repeating: .milliseconds(500), leeway: .milliseconds(100))
            source.setEventHandler { [weak self] in self?.probe() }
            self.timer = source
            source.resume()
        }
    }

    private func probe() {
        if let pending {
            if !reported && DispatchTime.now() >= pending + .seconds(1) {
                reported = true
                log.notice("主队列响应延迟，页面 \(self.page, privacy: .public)")
            }
            return
        }
        let start = DispatchTime.now()
        let label = page
        pending = start
        DispatchQueue.main.async {
            let elapsed = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            self.queue.async {
                guard self.pending == start else { return }
                self.pending = nil
                self.reported = false
                if elapsed >= 1000 {
                    self.log.notice("主队列已恢复，页面 \(label, privacy: .public)，延迟 \(elapsed) 毫秒")
                }
            }
        }
    }
}
