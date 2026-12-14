import Foundation
import LabsWebsiteCore

struct WebsiteDesignOption: Identifiable, Equatable {
    let id: String
    let title: String
    let draft: WebsiteDraft

    static func builtins(_ draft: WebsiteDraft) -> [Self] {
        ["极简品牌", "编辑杂志", "产品展示"].enumerated().map { index, title in
            var next = draft
            var look = draft.appearance ?? WebsiteAppearance()
            look.serif = index == 1
            look.titleSize = [68, 76, 56][index]
            look.spacing = [22, 18, 16][index]
            next.appearance = look
            for i in draft.blocks.indices {
                let block = draft.blocks[i]
                guard !["nav", "footer"].contains(block.preset) else { continue }
                var layout = block.layout
                let hero = block.preset.hasPrefix("hero")
                let image = block.elements.contains { $0.kind == .image }
                let grid = block.elements.contains { $0.kind == .items }
                layout.width = grid || image ? .wide : index == 1 ? .narrow : .regular
                layout.arrangement = image && index != 0 ? .split : .stack
                layout.mediaSide = index == 1 && i.isMultiple(of: 2) ? .start : .end
                layout.align = index == 0 && (!grid || hero) ? .center : .leading
                layout.columns = [3, 2, 4][index]
                layout.spacing = hero || index == 0 ? .spacious : .regular
                layout.surface = block.preset == "cta" ? .accent : hero && index == 2 ? .inverse :
                    (index != 0 && i.isMultiple(of: 2) ? .muted : .plain)
                if image { layout.crop = [.landscape, .portrait, .contain][index] }
                next.blocks[i].layout = layout
            }
            return Self(id: "local-\(index)", title: title, draft: next)
        }
    }

    /// 只发结构、字数与用户说明，不发送本地文件、链接、图片或项目路径。
    static func prompt(_ draft: WebsiteDraft, instructions: String, selected: String?) throws -> WebsiteAgentPrompt {
        let blocks = draft.blocks.filter { selected == nil || $0.id == selected }.map { block in
            ["id": block.id, "preset": block.preset, "layout": block.layout.arrangement.rawValue,
             "elements": block.elements.map { "\($0.kind.rawValue)(\($0.text.count)字,\($0.items.count)项)" }.joined(separator: ",")]
        }
        let data = try JSONEncoder().encode(blocks)
        return WebsiteAgentPrompt(system: """
        你是网页设计师。依据区块结构、内容密度及用户说明提出三套有显著差异、首屏与正文有主次的响应式版式。
        只返回 JSON 数组，不输出代码或解释。每套格式为 {"title":"中文方案名称","layouts":[{"id":"原区块id","arrangement":"stack","align":"leading","mediaSide":"end","columns":3,"width":"regular","spacing":"regular","surface":"plain","crop":"natural"}]}。
        每套必须覆盖输入的全部区块且每个恰好一次。arrangement 选 stack/split/bar（有独立 image 才用 split），align 选 leading/center/trailing，
        mediaSide 选 start/end，columns 为 1 到 6 的整数，width 选 narrow/regular/wide/full，spacing 选 compact/regular/spacious，
        surface 选 plain/muted/inverse/accent，crop 可省略或选 natural/landscape/portrait/square/contain。
        """, user: "设计要求：\(instructions.prefix(600))\n区块：\(String(decoding: data, as: UTF8.self))")
    }

    private struct Option: Decodable {
        struct Entry: Decodable {
            let id: String
            let layout: BlockLayout
            private enum CodingKeys: String, CodingKey { case id }
            init(from decoder: Decoder) throws {
                id = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .id)
                layout = try BlockLayout(from: decoder)
            }
        }
        let title: String
        let layouts: [Entry]
    }

    static func parse(_ text: String, draft: WebsiteDraft, selected: String?) throws -> [Self] {
        let error = WebsiteError("AI 方案结构或参数不完整，请重新生成。")
        var payload = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if payload.hasPrefix("```"), payload.hasSuffix("```"), let newline = payload.firstIndex(of: "\n") {
            payload = String(payload[newline...].dropLast(3))
        }
        let targets = Set(draft.blocks.map(\.id).filter { selected == nil || $0 == selected })
        guard !targets.isEmpty, text.utf8.count <= 200_000,
              let options = try? JSONDecoder().decode([Option].self, from: Data(payload.utf8)),
              options.count == 3 else { throw error }
        var results: [Self] = []
        for option in options {
            guard !option.title.isEmpty, option.title.count <= 40, option.layouts.count == targets.count,
                  Set(option.layouts.map(\.id)) == targets else { throw error }
            var next = draft
            for entry in option.layouts {
                guard WebsiteLimits.columns.contains(entry.layout.columns),
                      let i = next.blocks.firstIndex(where: { $0.id == entry.id }),
                      entry.layout.arrangement != .split || next.blocks[i].elements.contains(where: { $0.kind == .image })
                else { throw error }
                next.blocks[i].layout = entry.layout
            }
            guard !results.contains(where: { $0.draft == next }) else { throw error }
            results.append(Self(id: "ai-\(results.count)", title: "AI · " + option.title, draft: next))
        }
        return results
    }
}
