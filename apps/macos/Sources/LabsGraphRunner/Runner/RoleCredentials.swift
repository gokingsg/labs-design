import Foundation
import LabsAlpha

/// 角色 → 工作流凭证（`server/projects.js` 的 `role()`）。
///
/// - `generate` / `refine`：项目配了 canvas 统一工作流（`canvas` 角色条目）时，两个角色都改走
///   canvas 的工作流与令牌，并带 `unified` 标记（决定 M1/M2 请求里的 `mode` 字段）。
/// - 其余角色（creative、style、illustration、rationale、fusion、separation、vectorize、…）
///   直接按角色名取条目。
/// - 取不到返回 nil，由执行器给出源文案（「请在「Alpha 接入」登录 Alpha…」等），不得伪造结果。
public struct ResolvedRole: Equatable, Sendable {
    public var workflowId: String
    public var credential: AlphaCredential
    /// 是否走了 canvas 统一工作流（源 `isUnified()`）。
    public var unified: Bool

    public init(workflowId: String, credential: AlphaCredential, unified: Bool) {
        self.workflowId = workflowId
        self.credential = credential
        self.unified = unified
    }
}

public enum RoleCredentials {

    /// server/projects.js `role(name)`。
    public static func resolve(role: String, project: String, store: CredentialStore) -> ResolvedRole? {
        if role == "generate" || role == "refine",
           let canvas = store.credential(role: "canvas", project: project) {
            return ResolvedRole(workflowId: canvas.workflowId, credential: canvas.credential, unified: true)
        }
        guard let hit = store.credential(role: role, project: project) else { return nil }
        return ResolvedRole(workflowId: hit.workflowId, credential: hit.credential, unified: false)
    }

    /// server/projects.js `tokenForWorkflow(id)` 的角色探测顺序。
    /// （generate 对应 `workflowId/token`，refine 对应 `workflow2Id/tokenM2`，排在最后。）
    public static let workflowRoles = [
        "slideStyle", "deck", "slideStyleAuto", "vectorize", "separation", "rationale",
        "fusion", "canvas", "creative", "style", "illustration", "generate", "refine",
    ]

    /// 按工作流 id 反查凭证（素材继承时用）。
    public static func credentialForWorkflow(_ workflowId: String, project: String, store: CredentialStore) -> ResolvedRole? {
        for role in workflowRoles {
            if let hit = store.credential(role: role, project: project), hit.workflowId == workflowId {
                return ResolvedRole(workflowId: hit.workflowId, credential: hit.credential, unified: false)
            }
        }
        return nil
    }
}
