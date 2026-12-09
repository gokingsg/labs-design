import SwiftUI

/// 任务记录按「项目 · 画布工作流」或「应用」分组，组内按时间倒序；画布运行与应用运行打开到不同位置。
struct AppsTaskRecords: View {
    @ObservedObject var jobs: CanvasJobs
    let projects: [Project]
    let open: (CanvasJob) -> Void

    var body: some View {
        LabsSectionHeader("画布与应用运行", subtitle: "打开记录查看对应画布或已发布应用的运行结果")
        if let issue = jobs.issue { LabsHint(text: issue) }
        if jobs.records.isEmpty { LabsHint(text: "暂无画布或应用运行记录。") }
        else {
            // 用户反馈（2026-12-09）：同一项目同一工作流的运行放在一组；组按最近一次运行排序。
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                ForEach(Self.groups(jobs.records)) { group in
                    VStack(alignment: .leading, spacing: Labs.radiusS) {
                        HStack(spacing: Labs.radiusS) {
                            Image(systemName: group.isApp ? "square.grid.2x2" : "point.3.connected.trianglepath.dotted")
                                .foregroundStyle(Labs.muted)
                            Text(groupTitle(group)).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                            Text("\(group.records.count) 次运行").font(Labs.caption).foregroundStyle(Labs.muted)
                            Spacer(minLength: 0)
                        }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        LabsPanel(padding: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(group.records) { job in
                                    Button { open(job) } label: { row(job) }
                                        .buttonStyle(LabsPlainPressStyle())
                                        .accessibilityHint(job.app == nil ? "打开对应项目的专业画布" : "打开应用库中的这次运行")
                                    if job.id != group.records.last?.id { Divider().overlay(Labs.hairline) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    struct Group: Identifiable {
        let id: String
        let isApp: Bool
        var records: [CanvasJob]
    }

    /// 画布运行按项目（当前一个项目一条工作流）分组，应用运行按应用分组；保持记录原有的时间倒序。
    static func groups(_ records: [CanvasJob]) -> [Group] {
        var order: [String] = [], byKey: [String: Group] = [:]
        for job in records {
            let key = job.app.map { "app:\($0.id)" } ?? "canvas:\(job.projectId)"
            if byKey[key] == nil { order.append(key); byKey[key] = Group(id: key, isApp: job.app != nil, records: []) }
            byKey[key]?.records.append(job)
        }
        return order.compactMap { byKey[$0] }
    }

    private func groupTitle(_ group: Group) -> String {
        guard let first = group.records.first else { return "" }
        if let app = first.app { return "应用 · \(app.name)" }
        return canvasProjectLabel(first.labsProject, projects: projects) + " · 画布工作流"
    }

    private func row(_ job: CanvasJob) -> some View {
        HStack(spacing: Labs.gridGap) {
            Image(systemName: job.app == nil ? "clock" : "square.grid.2x2").font(Labs.body).foregroundStyle(Labs.muted)
            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                Text(job.app?.label ?? job.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                let node = job.mode == .node || job.app != nil ? nil : job.nodes.first { $0.id == job.focusNode }?.title
                let scope = job.app != nil ? "应用运行" : job.mode == .node ? "运行本节点" : job.mode == .simulate ? "模拟试跑" : "运行整图"
                Text([scope, node].compactMap { $0 }.joined(separator: " · "))
                    .font(Labs.caption).foregroundStyle(Labs.muted)
            }
            Spacer(minLength: 0)
            if job.mock { LabsBadge(text: "模拟", tone: .warning) }
            LabsBadge(text: job.status.label, tone: tone(job.status))
            VStack(alignment: .trailing, spacing: Labs.radiusXS) {
                let date = job.createdAt.formatted(.dateTime.year().month().day().hour(.twoDigits(amPM: .omitted))
                    .minute().second().locale(Locale(identifier: "zh_CN")))
                Text(date).accessibilityLabel("开始时间 \(date)")
                if job.status == .running {
                    TimelineView(.periodic(from: job.createdAt, by: 1)) { context in
                        Text("耗时 \(max(0, context.date.timeIntervalSince(job.createdAt)).formatted(.number.precision(.fractionLength(0)))) 秒")
                    }
                } else if let duration = job.durationMs {
                    Text("耗时 \((Double(duration) / 1_000).formatted(.number.precision(.fractionLength(1)))) 秒")
                } else { Text("耗时未知") }
            }.font(Labs.caption).monospacedDigit().foregroundStyle(Labs.muted)
            Image(systemName: "chevron.right").font(Labs.caption).foregroundStyle(Labs.muted)
        }.padding(Labs.gridGap).contentShape(Rectangle())
    }

    private func tone(_ status: CanvasJob.Status) -> LabsBadge.Tone {
        switch status {
        case .running: .accent
        case .done: .success
        case .review: .warning
        case .error: .danger
        case .interrupted: .neutral
        }
    }
}
