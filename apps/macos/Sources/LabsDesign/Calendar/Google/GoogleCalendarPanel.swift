import AppKit
import SwiftUI

struct GoogleCalendarToolbar: View {
    @ObservedObject var sync: GoogleCalendarSync
    let refresh: () -> Void
    @State private var showing = false

    var body: some View {
        LabsButton(title: "Google 日历 · \(sync.status.short)", symbol: "calendar") { showing.toggle() }
            .popover(isPresented: $showing, arrowEdge: .bottom) { GoogleCalendarPanel(sync: sync) }
            .onAppear { sync.calendarAppeared() }
            .onChange(of: sync.visibleEvents, initial: true) { refresh() }
    }
}

struct GoogleCalendarPanel: View {
    @ObservedObject var sync: GoogleCalendarSync

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            GoogleCalendarControls(sync: sync, inSettings: false)
            if !sync.calendars.isEmpty {
                LabsSectionHeader("同步的日历")
                ScrollView {
                    VStack(alignment: .leading, spacing: Labs.radiusM) {
                        ForEach(sync.calendars) { calendar in
                            let selected = sync.selected.contains(calendar.id)
                            let note = calendar.accessRole == "freeBusyReader" ? "仅忙闲" :
                                (!calendar.canReadEvents ? "不可读" : (calendar.primary ? "主日历" : nil))
                            HStack {
                                LabsButton(title: calendar.summary, symbol: selected ? "checkmark.square" : "square", kind: .quiet) {
                                    sync.setSelected(calendar.id, !selected)
                                }
                                .disabled(!calendar.canReadEvents || sync.busy || sync.status == .consentRequired)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityValue(note ?? (selected ? "已选中" : "未选中"))
                                Spacer(minLength: 0)
                                if let note { Text(note).font(Labs.caption).foregroundStyle(Labs.muted) }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: Labs.controlHeight * 6)
            }
            LabsButton(title: "管理授权", symbol: "arrow.up.right", kind: .quiet) {
                if let url = URL(string: "https://ai.insea.io") { NSWorkspace.shared.open(url) }
            }
        }
        .padding(Labs.pagePadding)
        .frame(width: Labs.searchWidth * 2 + Labs.pagePadding)
        .background(Labs.paper)
    }
}

struct GoogleCalendarControls: View {
    @ObservedObject var sync: GoogleCalendarSync
    let inSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            LabsSectionHeader("Google 日历", subtitle: sync.status.title)
            if inSettings, let connection = sync.connection, connection.isConnected {
                Text(connection.scopes.isEmpty ? "未授予任何范围" : "已授权范围")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                ForEach(Array(Set(connection.scopes)).sorted(), id: \.self) { scope in
                    Text(scope).font(Labs.micro).foregroundStyle(Labs.ink).textSelection(.enabled)
                }
            }
            if case .failed(let reason) = sync.status {
                Text(reason).font(Labs.caption).foregroundStyle(Labs.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if sync.status == .consentRequired {
                LabsButton(title: "以后自动允许", symbol: sync.rememberConsent ? "checkmark.square" : "square",
                           kind: .quiet) { sync.rememberConsent.toggle() }
                    .accessibilityValue(sync.rememberConsent ? "已勾选" : "未勾选")
                HStack {
                    LabsButton(title: "允许", kind: .primary) { sync.allowConsent() }
                    LabsButton(title: "取消") { sync.cancelConsent() }
                }
            } else if sync.status == .authorizing {
                LabsButton(title: "取消等待") { sync.cancelAuthorization() }
            } else {
                HStack {
                    LabsButton(title: !inSettings && sync.connection?.isConnected == true ? "重新授权" : "连接") {
                        sync.connect()
                    }.disabled(!sync.canConnect)
                    if !inSettings {
                        LabsButton(title: "同步", kind: .primary) { sync.syncNow() }.disabled(!sync.canSync)
                    }
                }
            }
        }
    }
}
