import Foundation

// WC01 实现（docs/22 §3.4）。WC00 只放空壳，保证其他卡能编译。

public enum WebsiteValidation: WebsiteValidating {
    public static func issues(_ draft: WebsiteDraft, availableAssets: Set<String>) -> [WebsiteIssue] { [] }
    public static func isValidHref(_ href: String) -> Bool { false }
}
