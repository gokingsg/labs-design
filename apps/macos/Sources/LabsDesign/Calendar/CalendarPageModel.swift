import Foundation
import LabsCalendarCore
import SwiftUI

/// 所有同步仓库方法由同一个后台 actor 调用。通知缓冲只保留最新的一次失效信号。
private actor CalendarRepositoryWorker {
    let repository: any CalendarRepository
    init(_ repository: any CalendarRepository) { self.repository = repository }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { stream in
            let observation = repository.observe { stream.yield(()) }
            stream.onTermination = { _ in observation.invalidate() }
            stream.yield(()) // 先注册，再读初始值，避免漏掉窗口间更新。
        }
    }

    func load(excluding owner: String) throws -> (items: [CalendarItem], members: [String]) {
        let items = try repository.load()
        let names = Set(items.flatMap { [$0.owner] + $0.participants })
        return (items, names.filter { !$0.isEmpty && $0 != owner }.sorted())
    }

    func save(_ item: CalendarItem, owner: String) throws { try repository.save(item, owner: owner) }
    func reorder(_ id: String, order: Double, owner: String) throws { try repository.reorder(id: id, order: order, owner: owner) }
    func delete(_ id: String, owner: String) throws { try repository.delete(id: id, owner: owner) }
}

struct CalendarPageRow: Identifiable, Sendable {
    let week: CalendarGridWeek
    let layout: CalendarWeekLayout
    let collapsed: CalendarWeekLayout.Overflow
    let byLane: [Int: [CalendarSegment]]
    let movingSegment: CalendarSegment?
    var id: CalendarDay { week.start }
}

enum CalendarPageDialog: Identifiable {
    case editor(CalendarItem), details(CalendarEntry)
    var id: String {
        switch self {
        case .editor(let item): return "editor:" + (item.id.isEmpty ? "draft" : item.id)
        case .details(let entry): return "details:\(entry.id)"
        }
    }
}

@MainActor
final class CalendarPageModel: ObservableObject {
    let owner: String
    private let todayProvider: () -> CalendarDay
    private let externalProvider: () -> [ExternalCalendarEvent]
    private let worker: CalendarRepositoryWorker?
    private var loadSequence = 0
    private var appliedLoad = 0
    private var external: [ExternalCalendarEvent] = []

    @Published private(set) var items: [CalendarItem] = []
    @Published private(set) var members: [String] = []
    @Published private(set) var mode: CalendarGridMode = .week
    @Published private(set) var cursor: CalendarDay
    @Published private(set) var member: String?
    @Published private(set) var today: CalendarDay
    @Published private(set) var rows: [CalendarPageRow] = []
    @Published private(set) var loaded = false
    @Published private(set) var loadError: String?
    @Published private(set) var writing = false
    @Published var expanded: CalendarDay?
    @Published var dialog: CalendarPageDialog?
    /// 预览关闭后要接着打开的弹窗。macOS 在同一弹窗里换内容会排错版，所以先关再开。
    private(set) var pendingDialog: CalendarPageDialog?

    var hasRepository: Bool { worker != nil }
    var activeMember: String { member ?? owner }
    var isMine: Bool { member == nil }

    /// 最新布局请求覆盖前一项；后台同一时刻只计算一份。epoch 防止切换视图或取消拖拽后出现旧预览。
    private struct LayoutRequest: Sendable {
        let epoch: Int
        let mode: CalendarGridMode
        let cursor: CalendarDay
        let member: String
        let items: [CalendarItem]
        let external: [ExternalCalendarEvent]
        let edit: DragEdit?

        func makeRows() -> [CalendarPageRow] {
            let local = items.filter { $0.involves(member) }
            let live = edit?.live(items: local)
            let draft = edit?.draftRange
            let movingID: CalendarEntry.ID? = live.map { .item($0.id) } ?? (draft == nil ? nil : .draft)
            return CalendarGridWeek.weeks(containing: cursor, mode: mode).map { week in
                let layout = CalendarWeekLayout.layout(weekStart: week.start, items: local, external: external, live: live, draft: draft)
                return CalendarPageRow(week: week, layout: layout,
                    collapsed: layout.overflow(maxVisibleLanes: CalendarGridMetrics.visibleLanes(mode)),
                    byLane: Dictionary(grouping: layout.segments, by: \.lane),
                    movingSegment: movingID.flatMap { id in layout.segments.first { $0.id == id } })
            }
        }
    }

    enum DragSource: Sendable {
        case create
        case entry(CalendarItem, CalendarDrag.Operation)
    }

    struct DragEdit: Sendable {
        let source: DragSource
        let anchor: CalendarDragGeometry.Hit
        let target: CalendarDragGeometry.Hit

        var draftRange: CalendarDayRange? {
            if case .create = source { return CalendarDayRange(anchor.day, target.day) }
            return nil
        }

        func live(items: [CalendarItem]) -> CalendarLiveRange? {
            guard case let .entry(item, operation) = source else { return nil }
            return CalendarDrag.adjust(item, operation: operation, anchor: anchor, target: target, neighbors: items)
        }
    }

    private var layoutEpoch = 0
    private var layoutPending: LayoutRequest?
    private var layoutTask: Task<Void, Never>?
    private var dragEdit: DragEdit?

    init(repository: (any CalendarRepository)?, owner: String,
         today: @escaping () -> CalendarDay = { .today() }, externalEvents: @escaping () -> [ExternalCalendarEvent] = { [] }) {
        self.worker = repository.map(CalendarRepositoryWorker.init)
        self.owner = owner
        todayProvider = today
        externalProvider = externalEvents
        let date = todayProvider()
        self.today = date; self.cursor = date
    }

    func newToday() {
        let day = todayProvider()
        newItem(CalendarDayRange(day, day), fromToolbar: true)
    }

    func observe(notify: @escaping (String) -> Void) async {
        guard let worker else { return }
        for await _ in await worker.changes() {
            if Task.isCancelled { break }
            await reload(notify: notify)
        }
    }

    func reload(notify: (String) -> Void = { _ in }) async {
        guard let worker else { return }
        loadSequence += 1
        let sequence = loadSequence
        do {
            let result = try await worker.load(excluding: owner)
            guard !Task.isCancelled, sequence >= appliedLoad else { return }
            appliedLoad = sequence
            let newExternal = externalProvider()
            let day = todayProvider()
            if day != today { today = day }
            if !loaded || items != result.items || external != newExternal {
                items = result.items; members = result.members; external = newExternal
                scheduleLayout()
            }
            if !loaded { loaded = true }
            if loadError != nil { loadError = nil }
        } catch {
            guard !Task.isCancelled, sequence >= appliedLoad else { return }
            appliedLoad = sequence
            let message = Self.message(error, fallback: "无法读取日历排期。")
            loadError = message
            notify(message)
        }
    }

    /// Google 缓存更新不需要重新读取本机排期。
    func reloadExternalEvents() {
        let events = externalProvider()
        guard external != events else { return }
        external = events
        layoutEpoch += 1
        // 账号退出或取消选择时，不在等待后台重排期间继续展示旧会议。
        rows = []
        if case .details(.external) = dialog { dialog = nil }
        scheduleLayout()
    }

    func setMode(_ value: CalendarGridMode) {
        guard mode != value else { return }
        mode = value; resetGrid()
    }

    func step(_ direction: Int) { cursor = mode.step(from: cursor, by: direction); resetGrid() }
    func goToToday() { today = todayProvider(); cursor = today; resetGrid() }

    func selectMember(_ name: String?) {
        guard member != name, name == nil || members.contains(name ?? "") else { return }
        member = name; resetGrid()
    }

    private func resetGrid() {
        expanded = nil; rows = []; dragEdit = nil; layoutEpoch += 1
        scheduleLayout()
    }

    func canEdit(_ item: CalendarItem) -> Bool { hasRepository && isMine && item.owner == owner }

    /// 点时间条先看预览；本人的排期在预览里点「编辑」再进编辑页。
    func open(_ entry: CalendarEntry) {
        guard dialog == nil, entry.id != .draft else { return }
        dialog = .details(entry)
    }

    /// 从预览进入编辑；取仓库里的最新版本，避免拿旧快照保存触发冲突。
    func edit(_ item: CalendarItem) {
        let latest = items.first { $0.id == item.id } ?? item
        guard canEdit(latest) else { return }
        pendingDialog = .editor(latest)
        dialog = nil
    }

    /// 弹窗关闭动画结束时调用：有排队的弹窗就接着打开。
    func dialogDismissed() {
        guard dialog == nil, let next = pendingDialog else { return }
        pendingDialog = nil
        dialog = next
    }

    func newItem(_ range: CalendarDayRange, fromToolbar: Bool = false) {
        guard hasRepository, dialog == nil, fromToolbar || isMine else { return }
        dialog = .editor(CalendarItem(title: "", url: "", start: range.start.text, end: range.end.text,
            color: CalendarPalette.defaults[0].hex, fromTime: "14:00", toTime: "15:00", owner: owner, level: .standard))
    }

    func toggleRow(_ row: CalendarPageRow) {
        guard dialog == nil else { return }
        if expanded == row.id { expanded = nil }
        else if row.layout.laneCount > CalendarGridMetrics.visibleLanes(mode) { expanded = row.id }
    }

    func preview(_ edit: DragEdit) {
        guard isMine, !writing, dialog == nil else { return }
        if case .entry(let item, _) = edit.source, !canEdit(item) { return }
        if dragEdit?.target == edit.target { return }
        dragEdit = edit; scheduleLayout()
    }

    func cancelDrag() {
        guard dragEdit != nil else { return }
        layoutEpoch += 1; dragEdit = nil; scheduleLayout()
    }

    func finish(_ edit: DragEdit, notify: (String) -> Void) async {
        defer { cancelDrag() }
        if let range = edit.draftRange { newItem(range); return }
        guard case .entry(let original, _) = edit.source, canEdit(original), !writing else { return }
        writing = true
        defer { writing = false }
        let snapshot = items
        let live = await Task.detached(priority: .userInitiated) {
            edit.live(items: snapshot.filter { $0.involves(original.owner) })
        }.value
        guard let live else { return }
        do { try await commitDrag(original, live, notify: notify) }
        catch { /* 下层已经展示仓库错误。 */ }
    }

    func commitDrag(_ original: CalendarItem, _ live: CalendarLiveRange, notify: (String) -> Void = { _ in }) async throws {
        guard canEdit(original), live.id == original.id, let worker else { throw CalendarStoreError.notOwner }
        if original.startDay != live.range.start || original.endDay != live.range.end {
            var item = original
            item.start = live.range.start.text; item.end = live.range.end.text; item.order = live.order
            try await perform(notify: notify) { try await worker.save(item, owner: owner) }
        } else if let order = live.order, order != original.order {
            try await perform(notify: notify) { try await worker.reorder(original.id, order: order, owner: owner) }
        }
    }

    func save(_ item: CalendarItem, notify: (String) -> Void) async throws {
        guard let worker, item.id.isEmpty || canEdit(item) else { throw CalendarStoreError.notOwner }
        try await perform(notify: notify) { try await worker.save(item, owner: owner) }
    }

    func delete(_ item: CalendarItem, notify: (String) -> Void) async throws {
        guard let worker, canEdit(item) else { throw CalendarStoreError.notOwner }
        try await perform(notify: notify) { try await worker.delete(item.id, owner: owner) }
    }

    private func perform(notify: (String) -> Void, operation: () async throws -> Void) async throws {
        do { try await operation() }
        catch {
            notify(Self.message(error))
            if (error as? CalendarStoreError) == .conflict { await reload(notify: notify) }
            throw error
        }
        await reload(notify: notify)
    }

    static func message(_ error: Error, fallback: String = "无法保存日历变更。") -> String {
        (error as? CalendarStoreError)?.description ?? fallback
    }

    private func scheduleLayout() {
        guard hasRepository, loaded || loadSequence > 0 else { return }
        layoutPending = LayoutRequest(epoch: layoutEpoch, mode: mode, cursor: cursor, member: activeMember,
            items: items, external: isMine ? external : [], edit: dragEdit)
        guard layoutTask == nil else { return }
        layoutTask = Task { [weak self] in
            while let request = self?.layoutPending {
                self?.layoutPending = nil
                let result = await Task.detached(priority: .userInitiated) { request.makeRows() }.value
                if self?.layoutEpoch == request.epoch { self?.rows = result }
            }
            self?.layoutTask = nil
        }
    }

    func waitForLayout() async { await layoutTask?.value }
}
