import Foundation
import LabsAlpha

/// 角色表与默认工作流映射。照搬 `server/projects.js` 的 `ACCESS_ROLES` 顺序、`role()` 的回退规则，
/// 以及 `server/index.js` `loadEnv` + `shared/alpha-access.js` `accessDefaults` 的默认工作流 id
/// （默认值来自 `server/.env.example` 的模板，仅工作流 id，不是凭证）。中文名取自
/// `AlphaAccessDialog.jsx` 的 roles 表。
enum AlphaAccessRoles {
    struct Role: Equatable, Sendable {
        let id: String
        let title: String
    }

    static let all: [Role] = [
        Role(id: "generate", title: "主视觉生成"),
        Role(id: "refine", title: "图像精修与终稿强化"),
        Role(id: "creative", title: "提示词优化"),
        Role(id: "illustration", title: "人物参考"),
        Role(id: "style", title: "插画风格"),
        Role(id: "fusion", title: "前景背景融合"),
        Role(id: "rationale", title: "设计说明"),
        Role(id: "separation", title: "前景背景分离"),
        Role(id: "vectorize", title: "PNG 转 SVG"),
        Role(id: "slideStyle", title: "PPT 样式探索"),
        Role(id: "slideStyleAuto", title: "PPT 风格自拟"),
        Role(id: "deck", title: "整套 PPT 生成"),
    ]

    /// 导入报告里还会出现、但不在可用性列表中的角色。
    private static let extraTitles: [String: String] = [
        "canvas": "统一工作流（生成与精修）",
        "presentation": "PPT 对话流",
    ]

    static func title(for role: String) -> String {
        all.first { $0.id == role }?.title ?? extraTitles[role] ?? role
    }

    /// projects.js 的两个 Alpha 项目档案（id 与名称原样）。
    static let projects: [(id: String, name: String)] = [
        ("4076", "Sea AI Design"),
        ("4336", "Sea AI Design BC"),
    ]

    static func projectName(for id: String) -> String {
        projects.first { $0.id == id }?.name ?? id
    }

    /// 默认工作流 id（`.env.example` 模板值）。4336 的 generate/refine 没有独立默认，
    /// 由 canvas 统一工作流覆盖（`backup` 构造把 workflowId/workflow2Id 置空）；
    /// 4336 的 vectorize 模板没有对应键 → 未映射。
    static let defaultWorkflows: [String: [String: String]] = [
        "4076": [
            "canvas": "27956", "generate": "27565", "refine": "27944",
            "illustration": "28049", "style": "28122", "creative": "28174",
            "fusion": "28243", "rationale": "28253", "separation": "28344",
            "vectorize": "28578", "slideStyle": "29723", "slideStyleAuto": "29754", "deck": "29769",
        ],
        "4336": [
            "canvas": "28188", "illustration": "28189", "style": "28190", "creative": "28191",
            "fusion": "28244", "rationale": "28254", "separation": "28345",
            "slideStyle": "29758", "slideStyleAuto": "29759", "deck": "29768",
        ],
    ]
}

/// 单个角色的可用性。`unmapped` 与 `missing` 对应源 `/api/alpha-access/status` 的同名结果，
/// 其余包一层 `AlphaAccessStatus`（令牌与账号两路，文案复用 PC04 的 `AlphaAccessCopy`）。
enum AlphaRoleAvailability: Equatable, Sendable {
    case unmapped
    case missing
    case status(AlphaAccessStatus)

    var accepted: Bool { self == .status(.accepted) }

    var message: String {
        switch self {
        case .unmapped: return "尚未接入工作流"   // connectionCopy.unmapped
        case .missing: return AlphaAccessCopy.message(for: .missing)
        case .status(let status): return AlphaAccessCopy.message(for: status)
        }
    }
}

struct AlphaRoleAvailabilityItem: Equatable, Identifiable, Sendable {
    var role: String
    var title: String
    var workflowId: String?
    var availability: AlphaRoleAvailability
    var id: String { role }
}

/// 可用性检查，照搬 `server/index.js` 的 `/api/alpha-access/status`：
/// 按角色解析（workflowId, 凭证）→ 无 workflowId 为 unmapped、无凭证为 missing、
/// 否则调传输层 `access`；同一 `workflowId + 凭证` 只查一次（源 `checks` Map）。
struct AlphaAccessChecker {
    var credentials: CredentialStore
    var transport: AlphaTransport
    /// 当前账号会话（已登录才返回会话值）。对应源 `userAccess?.credential(workflowId)`。
    var session: @Sendable () -> String?

    func check(project: String) async -> [AlphaRoleAvailabilityItem] {
        var resolved: [String: AlphaAccessStatus] = [:]
        var items: [AlphaRoleAvailabilityItem] = []
        for role in AlphaAccessRoles.all {
            let target = resolve(role: role.id, project: project)
            guard let workflowId = target.workflowId, !workflowId.isEmpty else {
                items.append(AlphaRoleAvailabilityItem(role: role.id, title: role.title,
                                                       workflowId: nil, availability: .unmapped))
                continue
            }
            guard let credential = target.credential else {
                items.append(AlphaRoleAvailabilityItem(role: role.id, title: role.title,
                                                       workflowId: workflowId, availability: .missing))
                continue
            }
            let key = Self.dedupeKey(workflowId: workflowId, credential: credential)
            let status: AlphaAccessStatus
            if let cached = resolved[key] {
                status = cached
            } else {
                status = await transport.access(workflowId: workflowId, credential: credential)
                resolved[key] = status
            }
            items.append(AlphaRoleAvailabilityItem(role: role.id, title: role.title,
                                                   workflowId: workflowId, availability: .status(status)))
        }
        return items
    }

    /// 解析角色 → (workflowId, 凭证)。照搬 projects.js `role()`：
    /// 配置了统一工作流（canvas）时 generate/refine 走 canvas 的工作流与令牌；
    /// 令牌缺失时回退账号会话凭证（源 `token || userAccess?.credential(workflowId)`）。
    func resolve(role: String, project: String) -> (workflowId: String?, credential: AlphaCredential?) {
        let defaults = AlphaAccessRoles.defaultWorkflows[project] ?? [:]
        let canvas = credentials.credential(role: "canvas", project: project)
        let canvasWorkflowId = canvas?.workflowId ?? defaults["canvas"]
        let unified = !(canvasWorkflowId ?? "").isEmpty
        var workflowId: String?
        var tokenCredential: AlphaCredential?
        if (role == "generate" || role == "refine") && unified {
            workflowId = canvasWorkflowId
            tokenCredential = canvas?.credential
        } else if let entry = credentials.credential(role: role, project: project) {
            workflowId = entry.workflowId
            tokenCredential = entry.credential
        } else {
            workflowId = defaults[role]
        }
        if let tokenCredential { return (workflowId, tokenCredential) }
        if let value = session(), AlphaSession.validCookie(value) { return (workflowId, .account(session: value)) }
        return (workflowId, nil)
    }

    /// 源 `workflowId+':'+token`：令牌按值区分，账号路径对应源的 `[object Object]`（每工作流一项）。
    static func dedupeKey(workflowId: String, credential: AlphaCredential) -> String {
        switch credential {
        case .token(let token): return "\(workflowId)#token:\(token)"
        case .account: return "\(workflowId)#account"
        }
    }
}
