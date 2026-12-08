import SwiftUI

/// A single time-ordered list with distinct destinations for draft and application runs.
struct AppsTaskRecords: View {
    @ObservedObject var jobs: CanvasJobs
    let projects: [Project]
    let open: (CanvasJob) -> Void

    var body: some View {
        LabsSectionHeader("画布与应用运行", subtitle: "打开记录查看对应画布或已发布应用的运行结果")
        if let issue = jobs.issue { LabsHint(text: issue) }
        if jobs.records.isEmpty { LabsHint(text: "暂无画布或应用运行记录。") }
        else {
            LabsPanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(jobs.records) { job in
                        Button { open(job) } label: { row(job) }
                            .buttonStyle(LabsPlainPressStyle())
                            .accessibilityHint(job.app == nil ? "打开对应项目的专业画布" : "打开应用库中的这次运行")
                        if job.id != jobs.records.last?.id { Divider().overlay(Labs.hairline) }
                    }
                }
            }
        }
    }

    private func row(_ job: CanvasJob) -> some View {
        HStack(spacing: Labs.gridGap) {
            Image(systemName: job.app == nil ? "clock" : "square.grid.2x2").font(Labs.body).foregroundStyle(Labs.muted)
            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                Text(job.app?.label ?? job.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                let node = job.mode == .node || job.app != nil ? nil : job.nodes.first { $0.id == job.focusNode }?.title
                Text([canvasProjectLabel(job.labsProject, projects: projects), node].compactMap { $0 }.joined(separator: " · "))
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
