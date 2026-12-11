import Foundation

public struct WebsiteAgentPlanner: WebsiteAgentPlanning {
    public init() {}

    // nil 表示生成；fill 的空选择按契约展开成全部区块。
    func fillScope(for request: WebsiteAgentRequest) throws -> Set<String>? {
        guard request.instructions.count <= WebsiteAgentLimits.instructions else {
            throw WebsiteAgentError(.invalidRequest, "补充要求不能超过 \(WebsiteAgentLimits.instructions) 字。")
        }
        switch request.task {
        case .generate(let brief):
            let clean = brief.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { throw WebsiteAgentError(.invalidRequest, "请先写一句网站简述。") }
            guard clean.count <= WebsiteAgentLimits.brief else {
                throw WebsiteAgentError(.invalidRequest, "网站简述不能超过 \(WebsiteAgentLimits.brief) 字。")
            }
            return nil
        case .fill(let ids):
            let available = Set(request.draft.blocks.map(\.id))
            guard !available.isEmpty else { throw WebsiteAgentError(.invalidRequest, "没有可填写的区块。") }
            let selected = Set(ids)
            guard selected.isSubset(of: available) else {
                throw WebsiteAgentError(.invalidRequest, "所选区块已不存在，请重新选择。")
            }
            return selected.isEmpty ? available : selected
        }
    }
}
