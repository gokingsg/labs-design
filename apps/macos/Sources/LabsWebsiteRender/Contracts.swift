import Foundation
import LabsWebsiteCore

// WC00 · 网站 HTML / CSS 生成契约（docs/22 §3.5）。只用 Foundation。
// 本文件由集成负责人维护。WC02 不得修改本文件；需要改契约时停下并在验收记录里说明。

/// 草稿里一个图片引用对应的本地文件。由调用方（LabsDesign）解析项目素材后提供。
public struct SiteAssetSource: Equatable, Sendable {
    public var reference: String      // asset:<项目ID>/<素材ID>
    public var assetID: String
    public var fileURL: URL
    public var fileExtension: String  // png / jpg / webp / gif / svg，小写
    public var width: Int?
    public var height: Int?
    public init(reference: String, assetID: String, fileURL: URL, fileExtension: String, width: Int? = nil, height: Int? = nil) {
        self.reference = reference; self.assetID = assetID; self.fileURL = fileURL
        self.fileExtension = fileExtension; self.width = width; self.height = height
    }
}

/// 生成的站点要带的一个图片文件。
public struct SiteAssetFile: Equatable, Sendable {
    public var source: SiteAssetSource
    public var path: String           // 站点内相对路径：assets/<素材ID>.<ext>
    public init(source: SiteAssetSource, path: String) { self.source = source; self.path = path }
}

public struct SiteFiles: Equatable, Sendable {
    public static let htmlPath = "index.html"
    public static let cssPath = "css/site.css"

    public var html: String
    public var css: String
    public var assets: [SiteAssetFile]  // 按首次出现顺序，去重
    /// 生成时被跳过的内容（引用无法解析的图片等），中文，供检查报告显示。
    public var notes: [String]
    public init(html: String, css: String, assets: [SiteAssetFile], notes: [String]) {
        self.html = html; self.css = css; self.assets = assets; self.notes = notes
    }
}

public protocol SiteBuilding {
    /// 同输入逐字相同的输出。空元素不输出；每个区块为 `<section data-block="<id>" data-preset="<preset>">`；
    /// HTML 只引用 `css/site.css` 与 `assets/…`，不含任何脚本与外部地址（用户填写的链接除外）。
    static func files(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                      resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles
}
