import SwiftUI

/// 「我的账号」页的 Alpha 区块：与设置「账号」页共用 `AlphaAccountCenter` 与登录状态组件。
struct AlphaAccountSection: View {
    @ObservedObject var center: AlphaAccountCenter = .shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            LabsPanel {
                HStack(alignment: .top, spacing: 16) {
                    Circle().fill(Labs.wash).frame(width: 52, height: 52)
                        .overlay(Image(systemName: "person").font(Labs.font(22)).foregroundStyle(Labs.muted))
                    AlphaLoginStateView(center: center)
                    Spacer(minLength: 0)
                }
            }
            LabsPanel(tinted: true) {
                LabsSectionHeader("授权与隐私", subtitle: "通过系统浏览器完成授权")
                Text("会话与工作流令牌只保存在 Keychain，不会写入文件或日志。凭据与各角色可用性在「设置 → 账号」中管理。")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                LabsButton(title: "打开账号设置", symbol: "gearshape") {
                    AlphaSettingsLink.openAccount { openSettings() }
                }.padding(.top, 12)
            }
        }
        .task { center.ensureChecked() }
    }
}
