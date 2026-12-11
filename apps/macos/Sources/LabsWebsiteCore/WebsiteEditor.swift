import Foundation

// WC01 实现（docs/22 §3.3）。WC00 只放空壳，保证其他卡能编译。

public enum WebsiteEditor: WebsiteEditing {
    public static func apply(_ edit: WebsiteEdit, to draft: inout WebsiteDraft,
                             ids: inout WebsiteIDGenerator) throws -> WebsiteSelection {
        throw WebsiteEditError(.invalidValue, "网站编辑尚未实现（WC01）。")
    }
}
