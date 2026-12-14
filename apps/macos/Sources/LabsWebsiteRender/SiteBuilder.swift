import Foundation
import LabsWebsiteCore

// 只生成文件描述；由调用方写入版本目录并执行双宽检查。

public enum SiteBuilder: SiteBuilding {
    public static func files(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                             resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        build(draft, style, projectName, false, resolveAsset)
    }

    /// 预览独用的缺项标记，正式构建没有打开该选项的入口。
    public static func preview(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                               resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        build(draft, style, projectName, true, resolveAsset)
    }

    private static func build(_ draft: WebsiteDraft, _ style: SiteStyle, _ projectName: String,
                              _ preview: Bool, _ resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        var renderer = BlockRenderer()
        renderer.preview = preview
        let sections = draft.displayed.blocks.map { renderer.section($0, resolveAsset: resolveAsset) }
        let document = HTMLNode.tag("html", [("lang", "zh-CN")], [
            .tag("head", [], [
                .tag("meta", [("charset", "utf-8")]),
                .tag("meta", [("name", "viewport"), ("content", "width=device-width, initial-scale=1")]),
                .copy("title", projectName),
                .tag("link", [("rel", "stylesheet"), ("href", SiteFiles.cssPath)]),
            ]),
            .tag("body", [], [.tag("main", [], sections)]),
        ])
        return SiteFiles(html: "<!doctype html>\n" + document.serialize() + "\n", css: SiteCSS.make(style, appearance: draft.appearance)
                         + (renderer.hasCoverArt ? SiteCSS.coverArt + "\n" : ""),
                         assets: renderer.assets, notes: renderer.notes)
    }
}
