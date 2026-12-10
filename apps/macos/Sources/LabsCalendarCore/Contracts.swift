import Foundation

// K0 · 工作日历原生契约（docs/21 §3）。只用 Foundation：不得引用界面、画布、执行与网络。
//
// 排期字段与网页版 `CalendarItem`（apps/renderer/src/types.ts）逐项对应，JSON 键名一致；
// 校验规则移植自 apps/server/src/server.mjs 的 `eventPatch` / `text` / `external` / `date`。
// 原生新增一个可选字段 `order`（泳道排序权重，来自用户自己的 work-flow 项目 js/store.js），
// 网页版读取时忽略未知字段，因此双向兼容。
//
// 本文件由集成负责人维护。K1 / K2 / K3 / K4 只能新增文件，不得修改本文件；
// 需要改契约时停下并在验收记录里说明。

// MARK: - 日期

/// 日历日期（不含时区）。`dayIndex` 为距 1970-01-01 的天数，拖拽与布局一律用整数天计算，
/// 避免 Date 的时区与夏令时问题（work-flow DEVLOG「坐标系统」）。
public struct CalendarDay: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let dayIndex: Int

    public init(dayIndex: Int) { self.dayIndex = dayIndex }

    /// 解析 `YYYY-MM-DD`；格式或日期无效（如 2026-02-30）返回 nil。
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), day >= 1, day <= CalendarDay.daysIn(year: year, month: month)
        else { return nil }
        dayIndex = CalendarDay.civilToDays(year: year, month: month, day: day)
    }

    public init(year: Int, month: Int, day: Int) {
        dayIndex = CalendarDay.civilToDays(year: year, month: month, day: day)
    }

    /// 取本地时区下 `date` 所在的日历日。
    public init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public static func today(calendar: Calendar = .current) -> CalendarDay { CalendarDay(date: Date(), calendar: calendar) }

    public var components: (year: Int, month: Int, day: Int) { CalendarDay.daysToCivil(dayIndex) }
    public var year: Int { components.year }
    public var month: Int { components.month }
    public var day: Int { components.day }

    /// `YYYY-MM-DD`。
    public var text: String {
        let c = components
        return String(format: "%04d-%02d-%02d", c.year, c.month, c.day)
    }
    public var description: String { text }

    /// 1 = 周一 … 7 = 周日（ISO）。1970-01-01 是周四。
    public var isoWeekday: Int { ((dayIndex % 7) + 7 + 3) % 7 + 1 }
    public var isWeekend: Bool { isoWeekday >= 6 }

    public func adding(days: Int) -> CalendarDay { CalendarDay(dayIndex: dayIndex + days) }
    /// 本周周一（Labs 周历从周一开始，docs/11、docs/05 §7）。
    public var weekStart: CalendarDay { adding(days: 1 - isoWeekday) }
    public var monthStart: CalendarDay { CalendarDay(year: year, month: month, day: 1) }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool { lhs.dayIndex < rhs.dayIndex }

    public static func daysIn(year: Int, month: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    // Howard Hinnant 的 days_from_civil / civil_from_days（公有领域算法）。
    static func civilToDays(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func daysToCivil(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let day = doy - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}

// MARK: - 排期

public enum CalendarItemKind: String, Codable, CaseIterable, Sendable {
    case design, meeting
    /// 界面文案（网页版 `category`）。
    public var label: String { self == .design ? "项目" : "会议" }
}

/// 网页版的主排/次排。原生界面已不再提供选择（2026-12-10 负责人决定，改用 `CalendarItemLevel`），
/// 字段保留以便与网页版数据互通；新建一律为 `primary`。
public enum CalendarItemPriority: String, Codable, CaseIterable, Sendable {
    case primary, secondary
    public var label: String { self == .primary ? "主排" : "次排" }
}

/// 优先级，P0 最高、P3 最低。原生新增（2026-12-10 负责人决定），取代界面上的主排/次排。
public enum CalendarItemLevel: String, Codable, CaseIterable, Comparable, Sendable {
    case p0 = "P0", p1 = "P1", p2 = "P2", p3 = "P3"
    public var label: String { rawValue }
    /// 新建排期的默认优先级。
    public static let standard = CalendarItemLevel.p2
    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// 一条排期。起止日期都包含在内。会议只记时长 `minutes`（2026-12-10 负责人决定，不记开始时间）；
/// 网页版与旧数据的会议带 `fromTime`–`toTime`（`HH:mm`），读入时换算成时长，保存后清空。
public struct CalendarItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    /// 外部原稿链接（Figma 画板或网页），选填；填写时仅 http/https。
    public var url: String
    public var description: String
    public var start: String
    public var end: String
    public var type: CalendarItemKind
    public var priority: CalendarItemPriority
    /// `#rrggbb`。
    public var color: String
    public var fromTime: String
    public var toTime: String
    /// 主责人显示名（本机为 Alpha 资料名，未登录为「本机用户」）。只有主责人能修改与移除。
    public var owner: String
    public var participants: [String]
    /// ISO 8601（带毫秒，UTC），由存储写入；用于并发冲突检查。
    public var updatedAt: String?
    /// 泳道排序权重，小者在上；新建取当前最大值 + 1。缺省时按原数组顺序。原生新增，可选。
    public var order: Double?
    /// 优先级 P0–P3。原生新增，可选；缺省（网页版或旧数据）见 `effectiveLevel`。
    public var level: CalendarItemLevel?
    /// 会议时长（分钟）。原生新增，可选；设计类为空。
    public var minutes: Int?

    public init(id: String = "", title: String, url: String, description: String = "",
                start: String, end: String, type: CalendarItemKind = .design, priority: CalendarItemPriority = .primary,
                color: String, fromTime: String = "", toTime: String = "", owner: String,
                participants: [String] = [], updatedAt: String? = nil, order: Double? = nil,
                level: CalendarItemLevel? = nil, minutes: Int? = nil) {
        self.id = id; self.title = title; self.url = url; self.description = description
        self.start = start; self.end = end; self.type = type; self.priority = priority; self.color = color
        self.fromTime = fromTime; self.toTime = toTime; self.owner = owner; self.participants = participants
        self.updatedAt = updatedAt; self.order = order; self.level = level; self.minutes = minutes
    }

    /// 会议时长（分钟）：优先 `minutes`，没有时由旧数据的起止时间换算。非会议为空。
    public var meetingMinutes: Int? {
        guard type == .meeting else { return nil }
        if let minutes { return minutes }
        guard let a = CalendarValidation.clockMinutes(fromTime), let b = CalendarValidation.clockMinutes(toTime), b > a
        else { return nil }
        return b - a
    }

    /// 实际使用的优先级：没设过时，网页版次排视为 P3，其余为默认 P2。
    public var effectiveLevel: CalendarItemLevel { level ?? (priority == .secondary ? .p3 : .standard) }

    public var startDay: CalendarDay? { CalendarDay(start) }
    public var endDay: CalendarDay? { CalendarDay(end) }

    /// 与闭区间 [from, to] 相交。
    public func intersects(_ from: CalendarDay, _ to: CalendarDay) -> Bool {
        guard let s = startDay, let e = endDay else { return false }
        return s <= to && e >= from
    }

    /// 是否出现在 `member` 的日历上（主责或参与）。
    public func involves(_ member: String) -> Bool { owner == member || participants.contains(member) }
}

/// 网页版的三种默认色（apps/renderer/src/Calendar.tsx `colors`）。界面可另给色板，但存储只认 `#rrggbb`。
public enum CalendarPalette {
    public static let defaults: [(name: String, hex: String)] = [("青绿", "#cce3da"), ("琥珀", "#f1dfb9"), ("雾蓝", "#d7dff1")]
}

// MARK: - 校验（移植 eventPatch）

public enum CalendarStoreError: Error, Equatable, Sendable, CustomStringConvertible {
    /// 字段不合法；消息与网页版服务端一致，可直接展示。
    case invalid(String)
    /// 只有主责人可以修改或移除。
    case notOwner
    /// 保存时带的 `updatedAt` 与存储中的不一致。
    case conflict
    case notFound
    /// 读写失败；消息为中文，可直接展示。
    case io(String)

    public var description: String {
        switch self {
        case .invalid(let message): return message
        case .notOwner: return "只有主责人可以修改排期。"
        case .conflict: return "排期已更新。请关闭编辑后重新打开。"
        case .notFound: return "这条排期已不存在。"
        case .io(let message): return message
        }
    }
}

public enum CalendarValidation {
    public static let titleLimit = 120
    public static let urlLimit = 2048
    public static let descriptionLimit = 1200
    public static let participantNameLimit = 80
    public static let participantLimit = 30

    /// 按 `eventPatch` 规范化并校验；`owner` 由调用方给出（提交的 owner 被忽略）。
    /// 不处理 `id` / `updatedAt` / `order`，原样保留。
    public static func normalized(_ item: CalendarItem, owner: String) throws -> CalendarItem {
        guard let s = CalendarDay(item.start), let e = CalendarDay(item.end), s <= e else {
            throw CalendarStoreError.invalid("请选择有效的开始与结束日期。")
        }
        guard isHexColor(item.color) else { throw CalendarStoreError.invalid("请选择有效颜色。") }
        if item.type == .meeting {
            guard let length = item.meetingMinutes, (1...meetingLimit).contains(length) else {
                throw CalendarStoreError.invalid("请选择会议时长。")
            }
        }
        var out = item
        out.title = try text(item.title, limit: titleLimit, required: true)
        // 原稿链接选填（2026-12-10 负责人决定）；填了就必须是有效的 HTTP(S) 链接。
        let url = try text(item.url, limit: urlLimit)
        out.url = url.isEmpty ? "" : try external(url)
        out.description = try text(item.description, limit: descriptionLimit)
        var seen = Set<String>()
        out.participants = try item.participants
            .map { try text($0, limit: participantNameLimit, required: true) }
            .filter { $0 != owner && seen.insert($0).inserted }
        if out.participants.count > participantLimit { out.participants = Array(out.participants.prefix(participantLimit)) }
        out.owner = owner
        out.start = s.text
        out.end = e.text
        // 不记开始时间：会议只留时长，设计类两者皆空。
        out.minutes = item.meetingMinutes
        out.fromTime = ""; out.toTime = ""
        return out
    }

    public static func isHexColor(_ value: String) -> Bool {
        value.count == 7 && value.hasPrefix("#") && value.dropFirst().allSatisfy(\.isHexDigit)
    }

    /// 会议时长上限（分钟）。
    public static let meetingLimit = 24 * 60

    /// `HH:mm` → 当天分钟数；不合法为空。
    public static func clockMinutes(_ value: String) -> Int? {
        guard isTime(value) else { return nil }
        let parts = value.split(separator: ":")
        return Int(parts[0])! * 60 + Int(parts[1])!
    }

    public static func isTime(_ value: String) -> Bool {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard value.count == 5, parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
        return (0...23).contains(h) && (0...59).contains(m)
    }

    static func text(_ value: String, limit: Int, required: Bool = false) throws -> String {
        if value.count > limit || (required && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            throw CalendarStoreError.invalid("请检查必填字段或内容长度。")
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func external(_ value: String) throws -> String {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else {
            throw CalendarStoreError.invalid("请输入有效的 HTTP 或 HTTPS 链接。")
        }
        return url.absoluteString
    }
}

// MARK: - 存储

/// 排期存储。生产实现为 K1 的文件存储（`<数据目录>/calendar/events.json`，docs/04 §12）；
/// 测试与界面预览用 `InMemoryCalendarRepository`。
///
/// 所有方法可在任意线程调用，实现须自行保证线程安全；文件读写不得在主线程做（调用方负责放到后台）。
public protocol CalendarRepository: AnyObject, Sendable {
    /// 全部排期，按 `order`（缺省按原顺序）排列。
    func load() throws -> [CalendarItem]
    /// 新建（`item.id` 为空）或更新。更新时 `item.updatedAt` 必须等于存储中的值，否则 `.conflict`；
    /// 已有记录的 owner 不是 `owner` 时 `.notOwner`。新建时分配 id；`order` 为空则取最大值 + 1。
    /// 返回写入后的记录（含新的 `updatedAt`）。
    @discardableResult
    func save(_ item: CalendarItem, owner: String) throws -> CalendarItem
    /// 只调整排序权重（拖动纵向排序），同样只允许主责人；不检查 `updatedAt`，但会刷新它。
    @discardableResult
    func reorder(id: String, order: Double, owner: String) throws -> CalendarItem
    func delete(id: String, owner: String) throws
    /// 存储内容被本进程或其它进程改变时回调（可在任意线程）。返回值释放即停止观察。
    func observe(_ handler: @escaping @Sendable () -> Void) -> CalendarObservation
}

public final class CalendarObservation: @unchecked Sendable {
    private let cancel: () -> Void
    private let lock = NSLock()
    private var cancelled = false
    public init(cancel: @escaping () -> Void) { self.cancel = cancel }
    public func invalidate() {
        let run = lock.withLock { () -> Bool in defer { cancelled = true }; return !cancelled }
        if run { cancel() }
    }
    deinit { invalidate() }
}

public enum CalendarClock {
    /// `updatedAt` 格式：ISO 8601、UTC、毫秒（与网页版 `new Date().toISOString()` 一致）。
    public static func stamp(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}

/// 内存实现：只用于测试与界面预览，不得作为生产存储（生产入口见 `CalendarRepositories.live`）。
public final class InMemoryCalendarRepository: CalendarRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CalendarItem]
    private var handlers: [UUID: @Sendable () -> Void] = [:]
    private var tick = 0

    public init(items: [CalendarItem] = []) { self.items = items }

    public func load() throws -> [CalendarItem] { lock.withLock { CalendarOrdering.sorted(items) } }

    public func save(_ item: CalendarItem, owner: String) throws -> CalendarItem {
        var record = try CalendarValidation.normalized(item, owner: owner)
        let saved: CalendarItem = try lock.withLock {
            tick += 1
            record.updatedAt = CalendarClock.stamp(Date(timeIntervalSince1970: 1_800_000_000 + Double(tick) / 1000))
            if item.id.isEmpty {
                record.id = "c-\(tick)-\(UUID().uuidString.prefix(6).lowercased())"
                if record.order == nil { record.order = (items.compactMap(\.order).max() ?? Double(items.count)) + 1 }
                items.append(record)
                return record
            }
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { throw CalendarStoreError.notFound }
            guard items[index].owner == owner else { throw CalendarStoreError.notOwner }
            guard items[index].updatedAt == item.updatedAt else { throw CalendarStoreError.conflict }
            if record.order == nil { record.order = items[index].order }
            items[index] = record
            return record
        }
        notify()
        return saved
    }

    public func reorder(id: String, order: Double, owner: String) throws -> CalendarItem {
        let saved: CalendarItem = try lock.withLock {
            guard let index = items.firstIndex(where: { $0.id == id }) else { throw CalendarStoreError.notFound }
            guard items[index].owner == owner else { throw CalendarStoreError.notOwner }
            tick += 1
            items[index].order = order
            items[index].updatedAt = CalendarClock.stamp(Date(timeIntervalSince1970: 1_800_000_000 + Double(tick) / 1000))
            return items[index]
        }
        notify()
        return saved
    }

    public func delete(id: String, owner: String) throws {
        try lock.withLock {
            guard let index = items.firstIndex(where: { $0.id == id }) else { throw CalendarStoreError.notFound }
            guard items[index].owner == owner else { throw CalendarStoreError.notOwner }
            items.remove(at: index)
        }
        notify()
    }

    public func observe(_ handler: @escaping @Sendable () -> Void) -> CalendarObservation {
        let key = UUID()
        lock.withLock { handlers[key] = handler }
        return CalendarObservation { [weak self] in self?.lock.withLock { _ = self?.handlers.removeValue(forKey: key) } }
    }

    private func notify() {
        let list = lock.withLock { Array(handlers.values) }
        list.forEach { $0() }
    }
}

public enum CalendarOrdering {
    /// 按 `order` 升序；缺省的保持原相对顺序并排在有值的之后（稳定）。
    public static func sorted(_ items: [CalendarItem]) -> [CalendarItem] {
        items.enumerated().sorted { a, b in
            switch (a.element.order, b.element.order) {
            case let (x?, y?): return x == y ? a.offset < b.offset : x < y
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return a.offset < b.offset
            }
        }.map(\.element)
    }
}

// MARK: - 外部日历（Google，K4 接入）

/// 从外部日历（首期为 Google 日历，经 Alpha 托管的 Google 授权读取）导入的日程。
/// 只读：在 Labs 内不能编辑、拖动或删除，点开跳 `htmlLink`；不写入 `events.json`，也不进团队共享。
/// 字段对应 Alpha「Google Calendar · New Event Invitation」事件变量（docs/21 §2）。
public struct ExternalCalendarEvent: Codable, Identifiable, Hashable, Sendable {
    /// `<calendarId>/<eventId>`，在缓存内唯一。
    public var id: String
    public var calendarId: String
    public var eventId: String
    public var summary: String
    public var description: String
    public var location: String
    /// 全天日程：`startDate`–`endDate`（含）；定时日程：本地时区下的日期与 `HH:mm`。
    public var isAllDay: Bool
    public var startDate: String
    public var endDate: String
    public var fromTime: String
    public var toTime: String
    public var organizer: String
    public var organizerName: String
    public var attendees: [String]
    /// Google 的 `status`：confirmed / tentative / cancelled。
    public var status: String
    /// 本人的回复：accepted / tentative / needsAction / declined；不明时为空串。
    public var responseStatus: String
    public var htmlLink: String
    public var meetingLink: String
    public var updatedAt: String

    public init(id: String, calendarId: String, eventId: String, summary: String, description: String = "",
                location: String = "", isAllDay: Bool, startDate: String, endDate: String, fromTime: String = "",
                toTime: String = "", organizer: String = "", organizerName: String = "", attendees: [String] = [],
                status: String = "confirmed", responseStatus: String = "", htmlLink: String = "", meetingLink: String = "",
                updatedAt: String = "") {
        self.id = id; self.calendarId = calendarId; self.eventId = eventId; self.summary = summary
        self.description = description; self.location = location; self.isAllDay = isAllDay
        self.startDate = startDate; self.endDate = endDate; self.fromTime = fromTime; self.toTime = toTime
        self.organizer = organizer; self.organizerName = organizerName; self.attendees = attendees
        self.status = status; self.responseStatus = responseStatus; self.htmlLink = htmlLink
        self.meetingLink = meetingLink; self.updatedAt = updatedAt
    }

    public var startDay: CalendarDay? { CalendarDay(startDate) }
    public var endDay: CalendarDay? { CalendarDay(endDate) }
    /// 默认显示规则：已取消、本人已拒绝的不显示。
    public var isVisibleByDefault: Bool { status != "cancelled" && responseStatus != "declined" }
}
