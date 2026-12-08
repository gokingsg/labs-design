import LabsAlpha
import SwiftUI

/// 画布「Alpha 访问」与属性栏提示共用的跳转：打开设置窗口的「账号」页。
/// 设置窗口的分页是 `SettingsView` 的私有状态（PC11 scope 只允许替换「账号」分支一行），
/// 这里记录请求并打开窗口；分页注入放开后由集成负责人把 `settingsTabRequest` 接到 SettingsView。
@MainActor
enum AlphaSettingsLink {
    static func openAccount(openSettings: () -> Void) {
        AlphaAccountCenter.shared.requestAccountTab()
        openSettings()
    }
}

/// 属性栏提示：执行方为 Alpha、但当前项目该角色不可用的节点显示一行提示并提供跳转。
struct AlphaRoleAccessHint: View {
    var role: String
    @ObservedObject var center: AlphaAccountCenter = .shared
    @Environment(\.openSettings) private var openSettings

    private var item: AlphaRoleAvailabilityItem? {
        center.availability[center.project]?.first { $0.role == role }
    }

    var body: some View {
        if item?.availability.accepted == true {
            EmptyView()
        } else {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .font(Labs.micro).foregroundStyle(Labs.warning).padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                        .font(Labs.micro).foregroundStyle(Labs.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("前往账号设置") { AlphaSettingsLink.openAccount { openSettings() } }
                        .buttonStyle(.plain)
                        .font(Labs.micro).foregroundStyle(Labs.link)
                }
            }
            .task { center.ensureChecked() }
        }
    }

    private var message: String {
        let title = AlphaAccessRoles.title(for: role)
        guard let item else {
            return "该节点由 Alpha「\(title)」执行；尚未检查当前项目（\(center.project)）的授权。"
        }
        return "当前 Alpha 项目（\(center.project)）「\(title)」不可用：\(item.availability.message)"
    }
}
