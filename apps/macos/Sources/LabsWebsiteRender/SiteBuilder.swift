import Foundation
import LabsWebsiteCore

// 只生成文件描述；由调用方写入版本目录并执行双宽检查。

public enum SiteBuilder: SiteBuilding {
    public static func files(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                             resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        var renderer = BlockRenderer()
        let sections = draft.blocks.map { renderer.section($0, resolveAsset: resolveAsset) }
        let document = HTMLNode.tag("html", [("lang", "zh-CN")], [
            .tag("head", [], [
                .tag("meta", [("charset", "utf-8")]),
                .tag("meta", [("name", "viewport"), ("content", "width=device-width, initial-scale=1")]),
                .copy("title", projectName),
                .tag("link", [("rel", "stylesheet"), ("href", SiteFiles.cssPath)]),
            ]),
            .tag("body", [], [.tag("main", [], sections)]),
        ])
        return SiteFiles(html: "<!doctype html>\n" + document.serialize() + "\n", css: SiteCSS.make(style),
                         assets: renderer.assets, notes: renderer.notes)
    }
}
