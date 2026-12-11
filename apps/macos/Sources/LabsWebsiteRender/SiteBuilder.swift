import Foundation
import LabsWebsiteCore

// WC02 实现（docs/22 §3.5）。WC00 只放空壳，保证其他卡能编译。

public enum SiteBuilder: SiteBuilding {
    public static func files(draft: WebsiteDraft, style: SiteStyle, projectName: String,
                             resolveAsset: (String) -> SiteAssetSource?) -> SiteFiles {
        SiteFiles(html: "", css: "", assets: [], notes: ["网站生成尚未实现（WC02）。"])
    }
}
