import Foundation

// WC00 · 站点风格（docs/22 §0「风格」）。数据由 `packages/render/catalog.mjs` 与 `figma-styles.mjs`
// 离线导出为 Resources/styles.json（53 套，顺序同网页版）。本文件由集成负责人维护。

public struct SiteStyle: Codable, Equatable, Identifiable, Sendable {
    public struct Typography: Codable, Equatable, Sendable {
        public var h1: Double?
        public var h2: Double?
        public var body: Double?
        public var bodyWeight: Int?
        public var headingWeight: Int?
        public var spacing: [Double]?
        public var radii: [Double]?
        public var buttonRadius: Double?
        public var family: String?
        public var titleFamily: String?
        public var lineHeight: Double?
    }

    public var id: String
    public var name: String
    public var description: String
    /// 四个代表色：文字、次要文字、边线、底色（内置 3 套只有这一组）。
    public var colors: [String]
    /// `web` / `app` / `mini`；内置 3 套为空。
    public var platform: String?
    /// 键：primary、primaryText、secondary、background、surface、surfaceMuted、sidebar、text、textSecondary、
    /// border、success、warning、danger（不一定齐全）。
    public var palette: [String: String]?
    public var typography: Typography?

    public var platformTitle: String {
        switch platform {
        case "web": "网页"
        case "app": "应用"
        case "mini": "小程序"
        default: "内置"
        }
    }
}

public enum SiteStyles {
    public static let fallbackID = "editorial"

    private struct File: Decodable { var styles: [SiteStyle] }

    /// 53 套风格，顺序同网页版。资源缺失或损坏时只返回空数组（由测试保证不会发生）。
    public static let all: [SiteStyle] = {
        guard let url = resourceURL(), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.styles
    }()

    public static func style(_ id: String?) -> SiteStyle? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// 草稿风格优先，其次项目风格，都不在 53 套里时用 `editorial`。
    public static func resolve(draft: String?, project: String?) -> SiteStyle? {
        style(draft) ?? style(project) ?? style(fallbackID)
    }

    /// 打包后先找 `Bundle.main.resourceURL` 下的 `LabsDesign_LabsWebsiteCore.bundle`，再用 `Bundle.module`（同 CP7）。
    static func resourceURL(appResources: URL? = Bundle.main.resourceURL) -> URL? {
        if let appResources,
           let bundle = Bundle(url: appResources.appendingPathComponent("LabsDesign_LabsWebsiteCore.bundle")),
           let url = bundle.url(forResource: "styles", withExtension: "json", subdirectory: "Resources") {
            return url
        }
        return Bundle.module.url(forResource: "styles", withExtension: "json", subdirectory: "Resources")
    }
}
