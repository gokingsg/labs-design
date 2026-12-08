import Foundation

/// 访问状态的中文文案。账号路径照搬 `server/alpha-session.js` 的 `accessErrors` 表；
/// `missing` / `denied` 是令牌路径状态，文案取自 `AlphaAccessDialog.jsx` 的 `connectionCopy`。
public enum AlphaAccessCopy {
    public static func message(for status: AlphaAccessStatus) -> String {
        switch status {
        case .accepted: return "API 凭据已通过验证"
        case .accountExpired: return "Alpha 登录已过期，请重新登录。"
        case .webAppDisabled: return "此工作流尚未开放 Alpha 账号访问，请联系管理员或导入授权配置。"
        case .accountDenied: return "当前 Alpha 账号没有此工作流的访问权限。"
        case .noPublishedVersion: return "此工作流没有可运行的已发布版本。"
        case .unreachable: return "暂时无法连接 Alpha，请重试。"
        case .missing: return "缺少凭据"
        case .denied: return "凭据未通过验证"
        }
    }
}

/// 真实传输层的错误。文案中文；任何分支都不包含令牌或会话原文（AGENTS 安全边界）。
public enum AlphaTransportError: Error, Equatable, CustomStringConvertible {
    /// 账号路径的访问拒绝（对应 alpha-session.js 的 `accessError(status)`）。
    case access(AlphaAccessStatus)
    /// 平台返回非 2xx。detail 为平台错误消息或截断正文（不含请求头）。
    case http(status: Int, detail: String)
    /// 上传失败（文案同 index.js `uploadImage`：「图片上传失败 HTTP …: …」）。
    case uploadFailed(status: Int, detail: String)
    /// 上传响应缺少 file_id（文案同 index.js `uploadImage`）。
    case missingFileId
    /// 连接超时。
    case timeout
    /// 网络不可达等连接错误（文案同 accessErrors.unreachable）。
    case network
    /// SSE 流结束但未收到完成事件（文案同 workflow-stream.js 末尾）。
    case streamEnded
    /// 响应体不是预期格式。
    case invalidResponse(String)

    public var description: String {
        switch self {
        case .access(let status): return AlphaAccessCopy.message(for: status)
        case .http(let status, let detail):
            return detail.isEmpty ? "请求失败 HTTP \(status)" : "请求失败 HTTP \(status)：\(detail)"
        case .uploadFailed(let status, let detail): return "图片上传失败 HTTP \(status): \(detail)"
        case .missingFileId: return "上传响应缺少 file_id"
        case .timeout: return "连接 Alpha 超时，请重试。"
        case .network: return "暂时无法连接 Alpha，请重试。"
        case .streamEnded: return "平台连接提前结束，未收到完成事件。"
        case .invalidResponse(let detail): return "平台响应格式错误：\(detail)"
        }
    }
}

public enum AlphaSecret {
    /// 诊断输出唯一允许的凭证形式：前 4 位 + 「…」（任务安全边界：日志与证据不得出现原文）。
    public static func masked(_ secret: String) -> String { String(secret.prefix(4)) + "…" }
}
