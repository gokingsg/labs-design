import Foundation
import LabsCalendarCore

/// K0 · 工作日历在应用内的服务入口（docs/21 §3）。由集成负责人维护，K2 / K3 / K4 只读取、不修改本文件。
///
/// - `repository`：生产存储。K1 合入后由集成负责人接成文件存储；接线前为 nil，页面须显示
///   「日历存储尚未接入」的空态，不得自行用内存存储代替（内存存储只用于测试与预览）。
/// - `owner`：当前身份。已登录 Alpha 时为资料名，否则为「本机用户」（与网页版 `localOwner` 一致）。
/// - `externalEvents`：外部日历（Google）缓存的日程，只读。K4 合入前为空数组。
@MainActor
enum CalendarServices {
    static var repository: CalendarRepository? = nil

    static var owner: String {
        let state = AlphaAccountCenter.shared.loginState
        if state.status == .signedIn, let name = state.profile?.name, !name.isEmpty { return name }
        return localOwnerName
    }

    static let localOwnerName = "本机用户"

    static var externalEvents: () -> [ExternalCalendarEvent] = { [] }

    /// 「周会演示」：参数为当前可见的团队排期与所在周的周一。K3 合入后由集成负责人接线；
    /// 为 nil 时按钮置灰并提示「周会演示尚未接入」。
    static var presentWeeklyMeeting: (([CalendarItem], CalendarDay) -> Void)? = nil

    /// 读取 Google 日程的 Alpha 工作流 id（已发布到团队项目、运行者本人授权，docs/21 §2.1）。
    /// 由集成负责人在工作流发布后填写；为 nil 时界面显示「Google 日历同步尚未配置」。
    static var googleEventsWorkflowId: String? = nil
}
