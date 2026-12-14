import Foundation

/// 空项目起稿。只预设信息结构、导航与真实的页内引用，不填虚构业务数据。
public enum WebsiteStarter: String, CaseIterable, Sendable {
    case event, portfolio

    public func blocks(ids: inout WebsiteIDGenerator) -> [WebsiteBlock] {
        let event = self == .event
        let sections: [(String, String)] = event
            ? [("nav","导航"),("hero-split","活动介绍"),("steps","活动议程"),("faq","常见问题"),("cta","报名方式"),("footer","页脚")]
            : [("nav","导航"),("hero-split","作品首页"),("cards","精选作品"),("split","创作过程"),("cta","联系合作"),("footer","页脚")]
        var result = sections.map { preset, name in
            var block = BlockPresets.makeBlock(preset, ids: &ids)!
            block.name = name
            return block
        }
        let targets = [2, 3, 4].map { (result[$0].name, "#" + result[$0].id) }
        for b in result.indices {
            var button = 0
            for e in result[b].elements.indices {
                var element = result[b].elements[e]
                switch element.kind {
                case .links:
                    let entries = b == 0 ? Array(targets.prefix(2)) : targets
                    element.items = zip(element.items, entries).map { item, target in
                        ElementItem(id: item.id, title: target.0, href: target.1)
                    }
                case .button:
                    if b == 4 {
                        element.text = event ? "立即报名" : "联系我"
                    } else {
                        let target = b == 0 || (event && button == 0) || (!event && button == 1) ? targets[2] : targets[0]
                        element.text = target.0
                        element.href = target.1
                    }
                    button += 1
                case .heading where (2...4).contains(b): element.text = result[b].name
                default: break
                }
                result[b].elements[e] = element
            }
        }
        result[0].layout.align = .center
        result[1].layout.crop = event ? .landscape : .portrait
        result[1].layout.surface = event ? .inverse : .plain
        result[2].layout.surface = event ? .plain : .muted
        result[3].layout.mediaSide = .start
        result[3].layout.spacing = .spacious
        result[4].layout.surface = event ? .accent : .inverse
        return result
    }
}
