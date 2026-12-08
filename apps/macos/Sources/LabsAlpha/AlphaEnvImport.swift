import Foundation

/// 授权配置（`node-canvas.env`）导入。
/// 解析规则逐行照搬 `shared/alpha-access.js` 的 `parseAlphaAccess`：
/// - 键必须出现在模板里（模板为 `server/.env.example` 的键名，只抄键名不抄值）；
/// - 令牌须匹配 `^[A-Za-z0-9._~+/-]{12,4096}={0,2}$`，工作流 id 须匹配 `^\d{1,12}$`；
/// - 重复键（同键出现两次且均有值）报 `invalidConfiguration`。
/// 键 → 项目 × 角色 的映射照搬 `server/projects.js` 与 `server/index.js` 的 `loadEnv`。
public enum AlphaEnvImport {

    public struct ImportReport: Equatable, Sendable {
        /// 已写入 Keychain 的角色，形如 `4336/slideStyle`。
        public var imported: [String] = []
        /// 跳过的键与原因（中文）。
        public var skipped: [Skipped] = []

        public struct Skipped: Equatable, Sendable {
            public var key: String
            public var reason: String
            public init(_ key: String, _ reason: String) { self.key = key; self.reason = reason }
        }
    }

    public struct ImportError: Error, Equatable, CustomStringConvertible {
        public var description: String
        public static let invalidConfiguration = ImportError(description: "授权配置无效：存在重复键，或令牌/工作流 id 格式不符。")
    }

    /// 模板键名表，抄自 `apps/node-canvas/server/.env.example`（2026-12-08 核对，只看键名与注释）。
    public static let templateKeys: Set<String> = [
        "ALPHA_PRESENTATION_TOKEN",
        "ALPHA_CANVAS_WORKFLOW_ID", "ALPHA_CANVAS_TOKEN",
        "ALPHA_TOKEN", "ALPHA_WORKFLOW_ID",
        "ALPHA_TOKEN_M2", "ALPHA_WORKFLOW2_ID",
        "ALPHA_ILLUSTRATION_WORKFLOW_ID", "ALPHA_ILLUSTRATION_TOKEN",
        "ALPHA_STYLE_WORKFLOW_ID", "ALPHA_STYLE_TOKEN",
        "ALPHA_CREATIVE_WORKFLOW_ID", "ALPHA_CREATIVE_TOKEN",
        "ALPHA_FUSION_WORKFLOW_ID", "ALPHA_FUSION_TOKEN",
        "ALPHA_RATIONALE_WORKFLOW_ID", "ALPHA_RATIONALE_TOKEN",
        "ALPHA_SEPARATION_WORKFLOW_ID", "ALPHA_SEPARATION_TOKEN",
        "ALPHA_VECTORIZE_WORKFLOW_ID", "ALPHA_VECTORIZE_TOKEN",
        "ALPHA_SLIDE_STYLE_WORKFLOW_ID", "ALPHA_SLIDE_STYLE_TOKEN",
        "ALPHA_SLIDE_STYLE_AUTO_WORKFLOW_ID", "ALPHA_SLIDE_STYLE_AUTO_TOKEN",
        "ALPHA_DECK_WORKFLOW_ID", "ALPHA_DECK_TOKEN",
        "ALPHA_4336_CANVAS_WORKFLOW_ID", "ALPHA_4336_CANVAS_TOKEN",
        "ALPHA_4336_ILLUSTRATION_WORKFLOW_ID", "ALPHA_4336_ILLUSTRATION_TOKEN",
        "ALPHA_4336_STYLE_WORKFLOW_ID", "ALPHA_4336_STYLE_TOKEN",
        "ALPHA_4336_CREATIVE_WORKFLOW_ID", "ALPHA_4336_CREATIVE_TOKEN",
        "ALPHA_4336_FUSION_WORKFLOW_ID", "ALPHA_4336_FUSION_TOKEN",
        "ALPHA_4336_RATIONALE_WORKFLOW_ID", "ALPHA_4336_RATIONALE_TOKEN",
        "ALPHA_4336_SEPARATION_WORKFLOW_ID", "ALPHA_4336_SEPARATION_TOKEN",
        "ALPHA_4336_SLIDESTYLE_WORKFLOW_ID", "ALPHA_4336_SLIDESTYLE_TOKEN",
        "ALPHA_4336_SLIDESTYLEAUTO_WORKFLOW_ID", "ALPHA_4336_SLIDESTYLEAUTO_TOKEN",
        "ALPHA_4336_DECK_WORKFLOW_ID", "ALPHA_4336_DECK_TOKEN",
    ]

    private static let tokenKeyPattern = #"^ALPHA_(?:[A-Z0-9_]*_)?TOKEN(?:_M2)?$"#
    private static let workflowKeyPattern = #"^ALPHA_[A-Z0-9_]*WORKFLOW[A-Z0-9_]*_ID$"#
    private static let tokenValuePattern = #"^[A-Za-z0-9._~+/-]{12,4096}={0,2}$"#
    private static let workflowValuePattern = #"^\d{1,12}$"#

    /// 键 → 项目 × 角色。4076 为无前缀键，4336 为 `ALPHA_4336_` 前缀（projects.js 的 backup 构造）。
    /// generate/refine 的旧键（ALPHA_TOKEN、ALPHA_TOKEN_M2）在配置了 canvas 统一工作流时被
    /// projects.js `role()` 忽略；此处仍按原角色导入，由上层按同一回退规则取用。
    private struct Mapping { let workflowKey: String?; let tokenKey: String; let project: String; let role: String }

    private static let mappings: [Mapping] = [
        // 4076（原项目，键名无前缀）
        Mapping(workflowKey: "ALPHA_CANVAS_WORKFLOW_ID", tokenKey: "ALPHA_CANVAS_TOKEN", project: "4076", role: "canvas"),
        Mapping(workflowKey: "ALPHA_WORKFLOW_ID", tokenKey: "ALPHA_TOKEN", project: "4076", role: "generate"),
        Mapping(workflowKey: "ALPHA_WORKFLOW2_ID", tokenKey: "ALPHA_TOKEN_M2", project: "4076", role: "refine"),
        Mapping(workflowKey: "ALPHA_ILLUSTRATION_WORKFLOW_ID", tokenKey: "ALPHA_ILLUSTRATION_TOKEN", project: "4076", role: "illustration"),
        Mapping(workflowKey: "ALPHA_STYLE_WORKFLOW_ID", tokenKey: "ALPHA_STYLE_TOKEN", project: "4076", role: "style"),
        Mapping(workflowKey: "ALPHA_CREATIVE_WORKFLOW_ID", tokenKey: "ALPHA_CREATIVE_TOKEN", project: "4076", role: "creative"),
        Mapping(workflowKey: "ALPHA_FUSION_WORKFLOW_ID", tokenKey: "ALPHA_FUSION_TOKEN", project: "4076", role: "fusion"),
        Mapping(workflowKey: "ALPHA_RATIONALE_WORKFLOW_ID", tokenKey: "ALPHA_RATIONALE_TOKEN", project: "4076", role: "rationale"),
        Mapping(workflowKey: "ALPHA_SEPARATION_WORKFLOW_ID", tokenKey: "ALPHA_SEPARATION_TOKEN", project: "4076", role: "separation"),
        Mapping(workflowKey: "ALPHA_VECTORIZE_WORKFLOW_ID", tokenKey: "ALPHA_VECTORIZE_TOKEN", project: "4076", role: "vectorize"),
        Mapping(workflowKey: "ALPHA_SLIDE_STYLE_WORKFLOW_ID", tokenKey: "ALPHA_SLIDE_STYLE_TOKEN", project: "4076", role: "slideStyle"),
        Mapping(workflowKey: "ALPHA_SLIDE_STYLE_AUTO_WORKFLOW_ID", tokenKey: "ALPHA_SLIDE_STYLE_AUTO_TOKEN", project: "4076", role: "slideStyleAuto"),
        Mapping(workflowKey: "ALPHA_DECK_WORKFLOW_ID", tokenKey: "ALPHA_DECK_TOKEN", project: "4076", role: "deck"),
        // PPT deck chatflow：.env.example 注释注明「chatflow 29458, project 4076 only」，
        // index.js `runChatflow` 固定 `/api/chatflows/29458/run/4.0`，故工作流 id 固定为 29458。
        Mapping(workflowKey: nil, tokenKey: "ALPHA_PRESENTATION_TOKEN", project: "4076", role: "presentation"),
        // 4336（BC 项目，ALPHA_4336_ 前缀；projects.js backup 构造，模板里没有 4336 的 vectorize/presentation）
        Mapping(workflowKey: "ALPHA_4336_CANVAS_WORKFLOW_ID", tokenKey: "ALPHA_4336_CANVAS_TOKEN", project: "4336", role: "canvas"),
        Mapping(workflowKey: "ALPHA_4336_ILLUSTRATION_WORKFLOW_ID", tokenKey: "ALPHA_4336_ILLUSTRATION_TOKEN", project: "4336", role: "illustration"),
        Mapping(workflowKey: "ALPHA_4336_STYLE_WORKFLOW_ID", tokenKey: "ALPHA_4336_STYLE_TOKEN", project: "4336", role: "style"),
        Mapping(workflowKey: "ALPHA_4336_CREATIVE_WORKFLOW_ID", tokenKey: "ALPHA_4336_CREATIVE_TOKEN", project: "4336", role: "creative"),
        Mapping(workflowKey: "ALPHA_4336_FUSION_WORKFLOW_ID", tokenKey: "ALPHA_4336_FUSION_TOKEN", project: "4336", role: "fusion"),
        Mapping(workflowKey: "ALPHA_4336_RATIONALE_WORKFLOW_ID", tokenKey: "ALPHA_4336_RATIONALE_TOKEN", project: "4336", role: "rationale"),
        Mapping(workflowKey: "ALPHA_4336_SEPARATION_WORKFLOW_ID", tokenKey: "ALPHA_4336_SEPARATION_TOKEN", project: "4336", role: "separation"),
        Mapping(workflowKey: "ALPHA_4336_SLIDESTYLE_WORKFLOW_ID", tokenKey: "ALPHA_4336_SLIDESTYLE_TOKEN", project: "4336", role: "slideStyle"),
        Mapping(workflowKey: "ALPHA_4336_SLIDESTYLEAUTO_WORKFLOW_ID", tokenKey: "ALPHA_4336_SLIDESTYLEAUTO_TOKEN", project: "4336", role: "slideStyleAuto"),
        Mapping(workflowKey: "ALPHA_4336_DECK_WORKFLOW_ID", tokenKey: "ALPHA_4336_DECK_TOKEN", project: "4336", role: "deck"),
    ]

    /// presentation chatflow 的固定工作流 id（来源见 mappings 注释）。
    public static let presentationWorkflowId = "29458"

    /// alpha-access.js `assignments`：解析 `KEY=value` 行，去掉首尾空白与成对引号。
    public static func assignments(_ text: String) -> [(key: String, value: String)] {
        text.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = String(rawLine)
            guard let match = line.wholeMatch(of: #/^\s*([A-Z][A-Z0-9_]*)\s*=\s*(.*?)\s*$/#) else { return nil }
            let key = String(match.1)
            var value = String(match.2)
            if value.count >= 2, let first = value.first, (first == "\"" || first == "'"), value.last == first {
                value = String(value.dropFirst().dropLast())
            }
            return (key, value)
        }
    }

    /// 照搬 `parseAlphaAccess(text, template)`：只收模板内的键，校验格式，重复键报错。
    public static func parseAlphaAccess(_ text: String) throws -> [String: String] {
        var config: [String: String] = [:]
        for (key, value) in assignments(text) {
            guard templateKeys.contains(key), !value.isEmpty else { continue }
            if config[key] != nil { throw ImportError.invalidConfiguration }
            if key.range(of: tokenKeyPattern, options: .regularExpression) != nil {
                guard value.range(of: tokenValuePattern, options: .regularExpression) != nil else {
                    throw ImportError.invalidConfiguration
                }
                config[key] = value
            } else if key.range(of: workflowKeyPattern, options: .regularExpression) != nil {
                guard value.range(of: workflowValuePattern, options: .regularExpression) != nil else {
                    throw ImportError.invalidConfiguration
                }
                config[key] = value
            }
        }
        return config
    }

    /// 一次性导入：解析 → 校验 → 按键写入 Keychain。明文只存在于调用方传入的字符串与本函数栈内，
    /// 不落盘、不写入报告（报告只含角色名与键名）。
    public static func `import`(_ text: String, into store: KeychainCredentialStore) throws -> ImportReport {
        // 先整体验证（重复键/格式错误会抛 invalidConfiguration），通过后才写 Keychain。
        let config = try parseAlphaAccess(text)
        var report = ImportReport()
        for (key, value) in assignments(text) {
            if !templateKeys.contains(key) {
                if !value.isEmpty { report.skipped.append(.init(key, "键不在模板中，已忽略")) }
                continue
            }
            if value.isEmpty { report.skipped.append(.init(key, "值为空，未导入")) }
        }
        for mapping in mappings {
            let token = config[mapping.tokenKey]
            let rawWorkflowId = mapping.workflowKey.flatMap { config[$0] }
            // presentation 无独立工作流键，id 固定（见 mappings 注释）
            let workflowId = rawWorkflowId ?? (mapping.role == "presentation" && token != nil ? presentationWorkflowId : nil)
            if let workflowId, let token {
                try store.store(workflowId: workflowId, token: token, role: mapping.role, project: mapping.project)
                report.imported.append("\(mapping.project)/\(mapping.role)")
            } else if token == nil, rawWorkflowId != nil {
                report.skipped.append(.init(mapping.tokenKey, "缺少令牌，该角色未导入"))
            } else if token != nil, rawWorkflowId == nil, mapping.workflowKey != nil {
                report.skipped.append(.init(mapping.workflowKey ?? mapping.tokenKey, "缺少工作流 id，该角色未导入"))
            }
            // 整组未填写时不重复报告：空值原因已在上面的 skipped 里逐键说明
        }
        return report
    }
}
