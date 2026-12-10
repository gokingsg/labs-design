import Foundation

public struct AlphaGoogleConnection: Decodable, Equatable, Sendable {
    public let isConnected: Bool
    public let scopes: [String]

    public var hasCalendarScopes: Bool {
        isConnected && Set(AlphaGoogleClient.requiredScopes).isSubset(of: Set(scopes))
    }

    private enum CodingKeys: String, CodingKey { case isConnected, scopes }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        isConnected = try fields.decode(Bool.self, forKey: .isConnected)
        scopes = try fields.decodeIfPresent([String].self, forKey: .scopes) ?? []
    }

    init(disconnected: Void) { isConnected = false; scopes = [] }
}

public struct AlphaGoogleCalendar: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let summary: String
    public let primary: Bool
    public let accessRole: String
    public let description: String?

    public var canReadEvents: Bool { ["owner", "writer", "reader"].contains(accessRole) }

    private enum CodingKeys: String, CodingKey { case id, summary, primary, accessRole, description }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        summary = try fields.decode(String.self, forKey: .summary)
        primary = try fields.decodeIfPresent(Bool.self, forKey: .primary) ?? false
        accessRole = try fields.decode(String.self, forKey: .accessRole)
        description = try fields.decodeIfPresent(String.self, forKey: .description)
    }
}

/// 日程输出的允许字段；不接收工作流提供的复合 ID 或日历 ID。
public struct AlphaGoogleEvent: Decodable, Equatable, Identifiable, Sendable {
    public var id: String { "\(calendarId)/\(eventId)" }
    public internal(set) var calendarId = ""
    public let eventId: String
    public let summary: String
    public let description: String
    public let location: String
    public let isAllDay: Bool
    public let startDate: String
    public let endDate: String
    public let fromTime: String
    public let toTime: String
    public let organizer: String
    public let organizerName: String
    public let attendees: [String]
    public let status: String
    public let responseStatus: String
    public let htmlLink: String
    public let meetingLink: String
    public let updatedAt: String
    public let eventType: String?

    private enum CodingKeys: String, CodingKey {
        case eventId, summary, description, location, isAllDay, startDate, endDate, fromTime, toTime
        case organizer, organizerName, attendees, status, responseStatus, htmlLink, meetingLink, updatedAt, eventType
    }
}

public struct AlphaGoogleEvents: Equatable, Sendable {
    public let events: [AlphaGoogleEvent]
    public let mock: Bool
}

public enum AlphaGoogleError: LocalizedError, Equatable, Sendable {
    case accountExpired, notConnected, authorizationRequired, consentRequired(Int), authorizationTimedOut
    case network, timedOut, invalidResponse, workflowFailed, workflowAccess, requestFailed(Int)

    public var errorDescription: String? {
        switch self {
        case .accountExpired: return "Alpha 会话不可用，请重新登录。"
        case .notConnected: return "尚未连接 Google 日历。"
        case .authorizationRequired: return "需要在浏览器中补充 Google 日历授权。"
        case .consentRequired: return "需要你允许工作日历读取 Google 日程。"
        case .authorizationTimedOut: return "等待 Google 授权超时，请重新授权。"
        case .network: return "无法连接 Alpha，请检查网络后重试。"
        case .timedOut: return "读取 Google 日历超时，请重试。"
        case .invalidResponse: return "Google 日历返回的数据格式不正确。"
        case .workflowFailed: return "Google 日程读取失败。请检查 Google 授权，或稍后重试。"
        case .workflowAccess: return "无法运行 Google 日历工作流，请联系管理员检查发布和访问权限。"
        case .requestFailed(let status): return "Alpha 的 Google 日历请求失败（HTTP \(status)）。"
        }
    }
}
