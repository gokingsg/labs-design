import AppKit
import LabsAlpha
import SwiftUI

/// 设置窗口「账号」页内容（StyleGuide.swift 的 `case "账号":` 分支）。
/// 布局对照 `AlphaAccessDialog.jsx`：登录状态区、导入授权配置、各角色可用性。
struct AlphaSettingsView: View {
    @ObservedObject var center: AlphaAccountCenter = .shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                AlphaLoginStateView(center: center)
                GoogleCalendarSection()
                Divider().overlay(Labs.hairline)
                AlphaImportSection(center: center)
                Divider().overlay(Labs.hairline)
                AlphaAvailabilityView(center: center)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { center.ensureChecked() }
    }
}

/// 登录状态区：未登录 / 等待浏览器授权（可取消）/ 已登录 / 退出登录。
/// 「我的账号」页复用同一组件，不写两份逻辑。
struct AlphaLoginStateView: View {
    @ObservedObject var center: AlphaAccountCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch center.loginState.status {
            case .restoring:
                Text("正在检查已保存的登录…")
                    .font(Labs.body).foregroundStyle(Labs.muted)
            case .waiting:
                Text("请在浏览器中完成登录。")
                    .font(Labs.body).foregroundStyle(Labs.ink)
            case .signingOut:
                Text("正在退出登录…")
                    .font(Labs.body).foregroundStyle(Labs.muted)
            case .signedIn:
                if let name = center.loginState.profile?.name {
                    HStack(spacing: 6) {
                        Text("已登录账号").font(Labs.body).foregroundStyle(Labs.muted)
                        Text(name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    }
                } else {
                    Text("已登录").font(Labs.body).foregroundStyle(Labs.ink)
                }
            case .signedOut:
                Text("使用 Alpha 账号登录，即可运行已向你开放的工作流。")
                    .font(Labs.body).foregroundStyle(Labs.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let issue = center.loginState.issue {
                Text(AlphaLoginCopy.message(for: issue))
                    .font(Labs.caption).foregroundStyle(Labs.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if center.loginState.status == .waiting {
                    LabsButton(title: "取消") { center.cancelSignIn() }.help("取消登录")
                }
                if center.loginState.status == .signedIn || center.loginState.issue == .clearFailed {
                    LabsButton(title: "退出") { center.signOut() }.help("退出登录")
                }
                if center.loginState.status == .signedOut {
                    LabsButton(title: "登录", kind: .primary) { center.signIn() }.help("登录 Alpha")
                }
            }
        }
    }
}

/// 导入授权配置：NSOpenPanel 选文件 → 读取一次 → AlphaEnvImport 写入 Keychain。
/// 不保留文件副本，不显示令牌；报告只含角色名与键名。
struct AlphaImportSection: View {
    @ObservedObject var center: AlphaAccountCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabsSectionHeader("导入授权配置", subtitle: "从 node-canvas.env 一次性导入工作流 id 与令牌")
            Text("文件内容只读取一次并写入 Keychain；不保留文件副本，不在界面显示令牌。")
                .font(Labs.caption).foregroundStyle(Labs.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                LabsButton(title: "导入", symbol: "doc") { pickAndImport() }.help("选择授权文件导入")
                if let issue = center.importIssue {
                    Text(issue).font(Labs.micro).foregroundStyle(Labs.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let report = center.importReport {
                if report.imported.isEmpty && report.skipped.isEmpty {
                    Text("文件里没有可导入的授权键。")
                        .font(Labs.caption).foregroundStyle(Labs.muted)
                }
                if !report.imported.isEmpty {
                    Text("已导入：" + report.imported.map(displayName).joined(separator: "、"))
                        .font(Labs.caption).foregroundStyle(Labs.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(report.skipped.enumerated()), id: \.offset) { _, skipped in
                    Text("\(skipped.key)：\(skipped.reason)")
                        .font(Labs.micro).foregroundStyle(Labs.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func displayName(_ imported: String) -> String {
        // 形如 "4336/slideStyle"
        let parts = imported.split(separator: "/")
        guard parts.count == 2 else { return imported }
        return "\(parts[0]) · \(AlphaAccessRoles.title(for: String(parts[1])))"
    }

    private func pickAndImport() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择授权配置文件（node-canvas.env）"
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        center.importConfiguration(text: text)
    }
}

/// 各角色可用性：按项目列出 12 个角色，状态照搬 /api/alpha-access/status。
/// 检查在后台任务执行，不阻塞 UI。
struct AlphaAvailabilityView: View {
    @ObservedObject var center: AlphaAccountCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabsSectionHeader("各角色可用性", subtitle: "检查各工作流当前的授权状态，无需启动运行") {
                LabsButton(title: center.checking ? "请稍候…" : "重新检查") { center.recheck() }
                    .disabled(center.checking)
            }
            HStack(spacing: 12) {
                Text("Alpha 项目").font(Labs.caption).foregroundStyle(Labs.muted)
                LabsSegmented(items: AlphaAccessRoles.projects.map(\.id),
                              label: { "\(AlphaAccessRoles.projectName(for: $0)) · \($0)" },
                              selection: Binding(get: { center.project }, set: { center.selectProject($0) }))
            }
            if let items = center.availability[center.project] {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        HStack(spacing: 8) {
                            Text(item.title).font(Labs.body).foregroundStyle(Labs.ink)
                            if let workflowId = item.workflowId {
                                Text(workflowId).font(Labs.micro).monospacedDigit().foregroundStyle(Labs.quiet)
                            }
                            Spacer(minLength: 8)
                            Text(item.availability.message)
                                .font(Labs.micro).foregroundStyle(tone(item.availability))
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.vertical, 6)
                        if item.id != items.last?.id { Divider().overlay(Labs.hairline) }
                    }
                }
            } else {
                Text(center.checking ? "正在检查…" : "尚未检查")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
            }
        }
    }

    private func tone(_ availability: AlphaRoleAvailability) -> SwiftUI.Color {
        switch availability {
        case .status(.accepted): return Labs.success
        case .unmapped, .missing: return Labs.muted
        case .status: return Labs.warning
        }
    }
}
