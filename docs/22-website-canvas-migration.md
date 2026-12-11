# 22 · 网站画布原生迁移计划（多 agent 并行）

> 2026-12-11 起草。负责人已确认：模块用 Swift 重写（W0）、网站数据存放在项目文件夹内（W3 位置）、先出方案与任务卡再开工。§2 其余决策待确认后派发第 0 批。
> 取代 docs/15 中 X16 的粗粒度任务卡。X16 原写作用域 `apps/macos/Sources/Website/**` 按本文 §3 改为两个新 target 加 `LabsDesign/Website/`（规格修正）。
> 目标读者：领取任务的 agent 与集成负责人。开工前按 AGENTS.md 读完必读文档，再读本文 §0–§3 和自己的任务卡。

## 0. 目标与边界

**完整迁移**指：网页版「网站工作台 → 交付与导出」（`apps/renderer/src/Website*.tsx`、`packages/modules/`、`packages/render/site.mjs`、`apps/server/src/website/`）的全部能力，在原生应用中以纯 Swift 实现，产物与网页版同构：

| 范围 | 内容 |
|---|---|
| 结构 | 34 个模块的模块库（6 个分类）、插入位、拖拽与上下移排序、复制、移除、变体选择、白模视图、单页最多 32 个区块、40 步撤销重做、「使用基础白模」起步 |
| 内容 | 按槽位类型（text / richText / link / media / list）生成表单；列表条目增删与上下限；素材从当前项目已登记素材中选；必填、长度、链接与素材校验，逐项显示问题 |
| 设计 | 确认生成计划；1440 / 375 双宽离屏渲染、整页截图、6 项检查（区块文案完整、所有区块已渲染、无运行错误、无横向溢出、图片与页面资源可加载、无白模样式残留）；互动预览；检查报告 |
| 版本 | 每次渲染生成一个版本，保留草稿快照；版本列表与恢复；草稿改动后当前版本失效 |
| 交付 | 双宽与全部检查通过才可导出；ZIP 内容与网页版一致；导出记录与再次打开；可将渲染截图与导出包保存到素材库（`AssetOrigin.website`） |

**不做**：新增或修改模块；改变槽位语义；在应用内运行 Node 或 React；用 WKWebView 承载编辑界面。WKWebView 只用于：渲染生成的网站 HTML（画板缩略、互动预览、双宽检查与截图），且只加载本地生成的文件，拦截其他一切导航（AGENTS.md SwiftUI 附加规则 3）。

**网页版是回归基准**：HTML 结构、CSS、检查规则与 ZIP 内容以源码和运行中的网页版为准。网页版的生成 HTML 来自 React `renderToString`；Swift 版必须输出与之等价的 HTML（§3.4 的比较规则）。

## 1. 现状盘点（迁移依据）

| 源（只读参考） | 规模 | 职责 | 迁到 |
|---|---|---|---|
| `packages/modules/catalog.mjs`、`data/modules.json`、`data/v6.json`、`data/wireframe.json` | 86 行 + 140 KB JSON | 34 个模块定义、中文名、别名、分类、槽位（text 141 / richText 58 / link 47 / list 39 / media 35）、变体、令牌、`rootOptions`、`moduleProperties` | WC01 |
| `packages/render/catalog.mjs`、`figma-styles.mjs` | 1,687 行 | 53 套站点风格（3 套内置 + 50 套 Figma 风格）的配色、调色板与字体 | WC01 |
| `apps/server/src/website/sections.mjs`、`packages/modules/src/values.mjs` | 114 行 | 草稿规范化、校验问题、链接与素材值规则 | WC01 |
| `packages/modules/src/site-document.mjs`、`registry.mjs`、`slot-preview.mjs`、`wireframe.mjs`、`content.mjs` | 268 行 | 文档骨架、模块分发、旧区块兜底、内容字段兜底、白模占位值与白模视图 | WC02 |
| 22 个基础模块 `packages/modules/<id>/index.mjs` + `styles.css` | 约 1,900 行 | React 组件；其中 accordion、card-grid、carousel、comparison、pricing、tab-switcher、video-section 7 个带交互状态 | WC03a / WC03b |
| `signature/sections.mjs`、`signature/styles.css`、`compute-selector/` | 约 3,350 行 | 9 个签名模块、符号表、部署方案选择 | WC03c |
| `signature/runtime/*.js`（不含 inside/） | 约 1,400 行 | 签名模块交互（原生 JS，不依赖 React） | WC04（原样拷贝） |
| `signature/runtime/inside/*` → `apps/renderer/dist/site-inside.js` | 预构建 540 KB | 产品展示 3D 画廊（含 three） | WC04（见 W5） |
| `src/site-runtime.mjs` → `apps/renderer/dist/site-runtime.js` | 预构建 383 KB | React 水合 + 挂载签名交互 | WC04（Swift 版改为原生 JS 运行时，见 W4） |
| `packages/render/site.mjs` | 169 行 | `siteFiles`（HTML + CSS 组装）、资源收集、双宽渲染与检查、`websiteZip` | WC02 / WC05 / WC06 |
| `apps/renderer/src/Website.tsx`、`WebsiteCanvas.tsx`、`WebsiteOptions.tsx`、`WebsiteHistory.tsx` | 556 行 | 三阶段工作台、画板、模块库、内容表单、版本、交付页 | WC07 / WC08 / WC09 |
| `apps/server/src/server.mjs` 网站相关路由、`store.mjs` | 约 90 行 | 草稿保存、渲染互斥、版本与恢复、导出记录 | WC05 / WC09 |
| `apps/server/src/website/pi.mjs` | 116 行 | 调用本机 Pi 命令行生成内容建议 | 见 W6 |

**原生依赖替换**：Chromium（Playwright）→ 离屏 WKWebView + `WKURLSchemeHandler`；React SSR → Swift HTML 构建器；`/usr/bin/zip` → 见 W7。均不新增第三方依赖。

## 2. 决策

| 编号 | 决策 | 建议 | 状态 / 影响 |
|---|---|---|---|
| W0 | 模块 HTML 生成方式 | Swift 重写 34 个模块的 HTML 生成；模块 CSS 作为静态资源原样拷贝（它是站点产物的一部分，不是应用界面） | **已确认 2026-12-11** |
| W1 | 新 target 划分 | `LabsWebsiteCore`（模型、目录、校验，只用 Foundation）、`LabsWebsiteRender`（HTML/CSS 构建与站点静态资源，只用 Foundation）；WebKit 相关的渲染检查、ZIP 与页面放 `LabsDesign/Website/` | 待确认；WC00 |
| W2 | 存储格式 | 见 §3.2。位置在项目文件夹内已确认；字段在 WC00 写入 docs/04 §15 后由负责人审 | **位置已确认**；字段待审 |
| W3 | 网页版旧网站项目 | 设置或项目详情提供「导入网页版网站」：读取 `Labs Design Browser` / `Labs Design` 的 `workspace.json` 中所选项目的 `sections`、`style` 与最近一次渲染目录，写入目标项目文件夹；旧数据只读不改。素材引用 `asset:<旧 id>` 按 A7 迁移记录映射，映射不到的留空并列入导入报告 | 待确认；WC09 |
| W4 | 导出站点里的交互脚本 | 网页版 `site-runtime.js` 是 React 水合包。Swift 版输出静态 HTML，另写一个不依赖 React 的原生 JS 运行时（实现 7 个交互模块 + 挂载签名交互 + 设置 `data-labs-site-ready`），文件名仍为 `site-runtime.js`，ZIP 结构不变。签名交互脚本按 `SOURCE.md` 原样拷贝 | 待确认；WC04。**规格修正**：ZIP 内 `site-runtime.js` 内容与网页版不同，行为须一致 |
| W5 | 产品展示 3D 画廊（`inside-sea`） | 首期把预构建的 `site-inside.js`（540 KB，含 three）作为站点静态资源随包，仅在页面使用该模块时写入导出目录；不在应用内执行，只在双宽检查与访客浏览器中运行 | 待确认；WC04。备选：首期标注「未启用」，模块库中收起该模块 |
| W6 | 「用 Pi 建议内容」 | 首期不做，界面不出现入口（不放假按钮）。后续二选一：走 Alpha 工作流，或调用用户本机已安装的 Pi 命令行 | 待确认 |
| W7 | ZIP 生成 | Swift 自写 ZIP 写入器（Compression 框架 raw deflate + CRC32），条目与顺序同网页版，结果可重复、可单测；不调用外部命令 | 待确认；WC06。备选：`Process` 调 `/usr/bin/zip`，与网页版完全同法 |
| W8 | 黄金样例 | 新增离线脚本 `tests/fixtures/website/export-website-fixtures.mjs`，只读调用源 JS 生成样例（每个模块 × 每个变体 × 示例内容 / 白模占位、53 套风格的 CSS 变量、规范化与校验用例、3 个完整页面的 `siteFiles`）。只在开发机离线运行，不进入应用 | 待确认；WC00 起骨架，WC01–WC03 各自补齐 |
| W9 | 「从参考导入」 | 依赖 X15 抓取，首期不出现入口 | 待确认 |

## 3. 目标结构与接口契约（WC00 落地，其余任务以此为准）

```
apps/macos/
  Package.swift                         WC00 独占
  Sources/
    LabsWebsiteCore/                    WC01   模型、模块目录、风格、规范化与校验（Foundation）
      Resources/  modules.json  v6.json  wireframe.json  styles.json
    LabsWebsiteRender/                  WC02/WC03/WC04   HTML 与 CSS 构建（Foundation）
      Document/  Modules/Core/  Modules/Signature/  Structure/
      Resources/  css/  runtime/  SOURCE.md
    LabsDesign/Website/                 WC05–WC10
      Render/   WC05（WKWebView 离屏渲染、截图、检查）
      Export/   WC06（ZIP、交付）
      Canvas/   WC07（画布页、模块库、画板）
      Options/  WC08（内容表单）
      Store/    WC09（持久化、版本、旧数据导入）
  Tests/
    LabsWebsiteCoreTests/  LabsWebsiteRenderTests/  LabsDesignTests/Website/
tests/fixtures/website/                 WC00 脚本骨架；样例由 WC01–WC03 生成
```

依赖方向：`LabsDesign → LabsWebsiteRender → LabsWebsiteCore`；`LabsDesign → LabsProjectStore`。`LabsWebsiteCore` 与 `LabsWebsiteRender` 不依赖 AppKit、WebKit 与网络。资源读取沿用 PC09 的做法：打包后优先 `Bundle.main.resourceURL`，找不到再用 `Bundle.module`。

### 3.1 草稿模型（与网页版 `ModuleSection` 同构）

```swift
public struct WebsiteSection: Codable, Equatable, Sendable {
    public var id: String            // ^[a-z0-9-]{1,60}$，页内唯一
    public var kind: String          // 模块 id 或旧别名（introduction/agenda/gallery/team/quotes/faq/signup）
    public var title: String         // 1–160 字
    public var body: String          // ≤ 6500 字
    public var action: String        // ≤ 80 字
    public var href: String          // ≤ 2048，空或有效链接
    public var variant: String
    public var options: JSONValue    // 按槽位规范化后的对象；未知字段丢弃（与 normalizeSections 一致）
}
public struct WebsiteDraft: Codable, Equatable, Sendable {
    public var schemaVersion: Int    // 1
    public var sections: [WebsiteSection]   // ≤ 32
    public var updatedAt: Date
}
```

风格不放草稿：沿用 `ProjectManifest.style`（已存在，值为风格 id，如 `editorial`）。`JSONValue` 复用 `LabsGraphCore` 的同名类型，或在 WC00 中于 `LabsWebsiteCore` 内定义等价类型（不让网站 target 依赖画布 target，由 WC00 定）。

### 3.2 项目文件夹内的文件（拟写入 docs/04 §15，待审）

| 路径 | 内容 | 写入 |
|---|---|---|
| `.labs/website.json` | `WebsiteDraft` | 原子写入，保留上一版 `.bak` |
| `.labs/website-versions.json` | 版本记录数组：网页版 `manifest.json` 全部字段（`id`、`version`、`runId`、`widths`、`createdAt`、`checks`、`generatedBy`）+ `sectionCount`、`style`、`snapshot`（当时的 `sections`）、`restorable`、`current`（是否与当前草稿一致） | 每次渲染成功后追加 |
| `产出/网站/<id>/` | `id = <projectId>-v<N>-<runId>`；`index.html`、`css/site.css`、`preview-desktop.png`、`preview-mobile.png`、`manifest.json`，按需 `site-runtime.js`、`site-inside.js`、`assets/` | 先写 `.render-*` 临时目录，全部完成后整体改名 |
| `导出/<项目名>-v<N>.zip` | 交付包 | 先写 `.` 开头临时文件再改名 |
| `.labs/website-exports.json` | 导出记录：`id`、`version`、`at`、`name`、`status`（`ok`/`blocked`）、`error` | 每次导出追加 |

素材引用：媒体槽位值为 `{"asset": "<引用>", "alt": "..."}`，`<引用>` 用 `LabsProjectStore` 现有格式 `asset:<projectId>/<assetId>`；渲染时只收集当前项目已登记的图片（png/jpg/webp），拷入 `assets/<assetId>.<ext>`，HTML 中写 `./assets/<文件名>`。网页版旧值 `asset:<id>` 由 W3 导入时转换。

`ProjectManifest` 不新增字段；项目列表里的 `sectionCount`、`websiteVersion` 由 WC09 从上述文件读出。

### 3.3 目录与校验 API（WC01）

```swift
public enum ModuleCatalog {
    static func module(_ kind: String) -> ModuleDefinition?          // 含别名
    static var categories: [(id: String, name: String, modules: [ModuleDefinition])]
    static func variant(_ module: ModuleDefinition, _ requested: String?) -> String
    static func slots(_ module: ModuleDefinition, variant: String) -> OrderedSlots   // 保持 JSON 中的槽位顺序
    static func rootOptions(_ section: WebsiteSection) -> JSONValue
    static func titleSlot(_ slots: OrderedSlots) -> String?
    static func copySlot(_ slots: OrderedSlots) -> String?
    static func defaultSection(_ kind: String, id: String) -> WebsiteSection
}
public enum WebsiteValidation {
    static func normalize(_ sections: [WebsiteSection]) throws -> [WebsiteSection]   // 错误文案与 sections.mjs 一致
    static func issues(_ section: WebsiteSection, availableAssets: Set<String>) -> [SectionIssue]
}
public enum SiteStyles {
    static var all: [SiteStyle]                       // 53 套，顺序同网页版
    static func properties(_ style: SiteStyle?, wireframe: Bool) -> [(String, String)]   // CSS 变量，顺序同 moduleProperties
}
```

槽位顺序必须保持：表单字段顺序、`titleSlot`、`placeholderValues` 都依赖 JSON 键序。

### 3.4 HTML 构建与比较规则（WC02/WC03）

```swift
public struct SiteFiles { public let html: String; public let css: String }
public enum SiteBuilder {
    static func files(name: String, style: SiteStyle, sections: [WebsiteSection],
                      resources: [String: String], runtime: RuntimeFiles) -> SiteFiles   // 对应 siteFiles
    static func sectionHTML(_ section: WebsiteSection, mode: RenderMode, resources: [String: String]) -> String   // 画板缩略用
}
public enum RenderMode { case design, structure }
```

- 每个模块一个 `ModuleRenderer`（`func render(content:variant:resolveAsset:) -> HTMLNode`）。`HTMLNode` 是轻量树，统一负责转义与序列化，模块代码不得拼接未转义字符串。
- **比较规则**：与源 `renderToString` 输出比较前，双方都做同一归一化：去掉 React 文本分隔注释 `<!-- -->`、属性按名称排序、`style` 属性按声明拆分后排序、连续空白折叠。归一化后逐字相等才算通过。归一化函数放在测试目标里，两边共用同一规则。
- 带交互状态的模块，静态 HTML 取初始状态（与 SSR 一致）；运行时行为由 WC04 的脚本接管。
- 站点 CSS = 页面基础样式（`site.mjs` 中的固定段）+ 风格变量 + 模块 CSS（`src/styles.css` 及其 `@import` 展开后的结果）。模块 CSS 在 WC00 中离线展开成一个资源文件，应用内不做 `@import` 解析。

### 3.5 渲染与检查（WC05）

```swift
@MainActor public protocol WebsiteRendering {
    func render(project: ProjectFolder, draft: WebsiteDraft, style: SiteStyle) async throws -> WebsiteVersionRecord
}
```

- 离屏 `WKWebView`，`websiteDataStore = .nonPersistent()`；用自定义 scheme（如 `labs-site://render/`）配 `WKURLSchemeHandler`，只回应临时目录内的文件，其余请求一律失败并计入「图片与页面资源可加载」。
- 每个宽度：加载 `index.html` → 有运行时则等待 `data-labs-site-ready`（5 秒超时计入运行错误）→ 懒加载图片改为立即加载并等待解码 → 整页截图 → 执行检查脚本取 `texts/sections/overflow/broken/wireframe`。运行错误通过注入的 `window.onerror` / `console.error` 钩子经 `WKScriptMessageHandler` 回传。
- 整页截图：按内容高度调整离屏视图尺寸后 `takeSnapshot`；超过单张上限时分段截取再拼接（拼接在 Core Graphics 中完成）。
- 检查文案与判定同 `site.mjs`；`generatedBy` 写「模块设计引擎」（有运行时）或「模块静态渲染」。
- 同一项目同时只允许一次渲染；草稿或风格在渲染期间改动时，新版本仍写入但不标为当前版本（同网页版）。

## 4. 任务卡

通用要求：遵守 AGENTS.md（中文文案、无 emoji、只用 LabsTokens/LabsUI、二级页面走 `PageScaffold`、不加依赖、不碰源项目与 SpaceDesign）；只写本卡 `write:` 范围；改 §3 契约须先在本文提修订并通知集成负责人；交付时写 `docs/evidence/<任务号>/验收.md`（做了什么、怎么验证、没验证什么，附与网页版逐项对照表），并更新 `docs/STATUS.md` 对应行。源实现只读，不得在应用中运行 Node 或 React。

### WC00 · 工程骨架与契约（串行，先做）
- write: `apps/macos/Package.swift`、`Sources/LabsWebsiteCore/Contracts.swift`、`Sources/LabsWebsiteRender/Contracts.swift`、两个 target 的 `Resources/`（离线拷入 `modules.json`、`v6.json`、`wireframe.json`，导出 `styles.json`，展开后的模块 CSS，附 `SOURCE.md`）、`Tests/LabsWebsiteCoreTests/`、`Tests/LabsWebsiteRenderTests/` 占位、`tests/fixtures/website/export-website-fixtures.mjs` 骨架、docs/04 §15、本文 §3 修订
- 依赖: W1、W2、W8 确认
- 验收: `swift build`、全量 `swift test` 不退化；应用照常启动；docs/04 §15 提交负责人审阅（单独提交）。
- 估时: 1 天

### WC01 · WebsiteCore：模块目录、风格、规范化与校验
- write: `Sources/LabsWebsiteCore/**`、`Tests/LabsWebsiteCoreTests/**`、`tests/fixtures/website/core/**`
- 依赖: WC00
- 参考: `catalog.mjs`、`render/catalog.mjs`、`figma-styles.mjs`、`sections.mjs`、`values.mjs`、`WebsiteCanvas.tsx` 中 `defaultSection`
- 内容: §3.3 全部 API；中文名、别名与旧名；6 个分类；53 套风格与 `moduleProperties`（含字体、字号、圆角覆盖与 family 合法性校验）；`normalize` 与 `issues`（错误文案逐字一致）；`placeholderValues`。
- 验收: 黄金样例全部一致（模块数、每个模块变体与槽位顺序、`rootOptions`、53 套风格的变量表、规范化与校验用例 ≥ 40 条含异常路径）。
- 估时: 2–3 天

### WC02 · Render 基础：文档骨架、白模与兜底
- write: `Sources/LabsWebsiteRender/Document/**`、`Sources/LabsWebsiteRender/Structure/**`、`Tests/LabsWebsiteRenderTests/Document/**`、`tests/fixtures/website/document/**`
- 依赖: WC01
- 参考: `site.mjs` 的 `siteFiles`、`site-document.mjs`、`registry.mjs`（`ContentFields`、`ComputeModules`、`PlainLegacy`）、`slot-preview.mjs`、`wireframe.mjs`
- 内容: `HTMLNode` 与序列化、转义；`SiteBuilder.files`（HTML 外壳、内联数据块、CSS 组装）；区块外壳（标题兜底、额外正文与链接）；旧区块、内容字段兜底、部署方案选择；白模视图（`ProductionWireframe` / `SlotPreview`）；模块渲染注册表（未实现的模块走内容字段兜底并在测试中列出）。
- 验收: 3 个完整页面的 `siteFiles` 与白模视图按 §3.4 规则逐字一致；转义用例覆盖 `<>&"'` 与 `</script>`。
- 估时: 2 天

### WC03a · 基础模块（一）
- write: `Sources/LabsWebsiteRender/Modules/Core/` 下 navigation、hero、cta、promo-banner、footer、card-grid、feature-list、carousel、content-stream、tab-switcher、feature-section 的文件；对应测试与样例
- 依赖: WC02
- 验收: 11 个模块 × 全部变体 × 示例内容 / 白模占位，黄金样例一致。
- 估时: 3 天

### WC03b · 基础模块（二）
- write: `Sources/LabsWebsiteRender/Modules/Core/` 下 accordion、editorial、video-section、process-timeline（含 diagram）、logo-trust-wall、testimonials、data-metrics、benchmark-chart、comparison、pricing、form、proof-strip、contact-banner 的文件；对应测试与样例
- 依赖: WC02
- 验收: 同 WC03a（13 个模块）。
- 估时: 3 天

### WC03c · 签名模块
- write: `Sources/LabsWebsiteRender/Modules/Signature/**`；对应测试与样例
- 依赖: WC02
- 参考: `signature/sections.mjs`、`compute-selector/`
- 内容: masthead、compute-tour、group-proof、model-services、infra-topology、inside-sea、workflow、workload-contact、site-footer 与符号表、`sea-v6` 外壳（`data-inside-runtime`）。
- 验收: 9 个模块黄金样例一致。
- 估时: 3 天

### WC04 · 导出站点运行时
- write: `Sources/LabsWebsiteRender/Resources/runtime/**`、`Sources/LabsWebsiteRender/Runtime/**`、`Tests/LabsWebsiteRenderTests/Runtime/**`
- 依赖: WC00（可与 WC02/WC03 并行，用黄金样例 HTML 测试）
- 内容: 按 W4 手写不依赖 React 的 `site-runtime.js`：7 个交互模块的行为与网页版一致（展开收起、切换、轮播、筛选、对比方案、价格周期、视频播放），键盘可达性按模块 `contract.keyboard`；挂载签名交互；设置 `data-labs-site-ready`。签名运行时原样拷贝并记录来源；按 W5 处理 `site-inside.js`。`RuntimeFiles` 决定哪些文件写入导出目录。
- 验收: 在离屏 WKWebView 中对每个交互模块跑脚本化操作并断言 DOM 状态；与网页版同页面的操作结果对照表；签名页 `data-sc-render-ready` 置位。
- 估时: 2–3 天

### WC05 · WebsiteRenderer：双宽渲染、截图与检查
- write: `Sources/LabsDesign/Website/Render/**`、`Tests/LabsDesignTests/Website/Render/**`
- 依赖: WC02（用 WC02 产物与黄金样例 HTML 即可开工）、WC09 的版本写入接口
- 内容: §3.5 全部；画板缩略用的单区块快照（按区块内容哈希缓存，宽 1440 缩放显示）；互动预览视图（只读 WKWebView，拦截外部导航，外链交给系统浏览器前确认）。
- 验收: 6 项检查各有一个故意失败的用例；整页截图高度与页面一致；外部请求被拦截并判为失败；连续渲染 10 次无泄漏（离屏视图释放）。
- 估时: 3 天

### WC06 · ZIP 与交付
- write: `Sources/LabsDesign/Website/Export/**`、`Tests/LabsDesignTests/Website/Export/**`
- 依赖: WC05、WC09
- 内容: 按 W7 的 ZIP 写入器；导出门禁（缺 1440/375、检查未全过、渲染证据缺失，文案同 `websiteZip`）；导出记录；交付页（`PageScaffold`）；「保存到素材库」接 `AssetOrigin.website`。
- 验收: 导出包用 `unzip -t` 与 `ditto -x -k` 均可解开；条目与网页版同项目导出包一致；解压后断网用 Safari 打开 `index.html` 可交互（截图）。
- 估时: 1–2 天

### WC07 · 网站画布页面：阶段、大纲、模块库与画板
- write: `Sources/LabsDesign/Website/Canvas/**`、`Tests/LabsDesignTests/Website/Canvas/**`
- 依赖: WC01；缩略图接 WC05（之前用占位框）
- 参考: `Website.tsx`、`WebsiteCanvas.tsx`；Figma 白模「演示与网站」列；docs/16、docs/17
- 内容: 结构 / 内容 / 设计三阶段切换；左侧大纲；模块库（分类、搜索、插入位）；变体选择；画板（原生列表 + 区块缩略，选中、拖拽排序用 SwiftUI 原生拖放、插入位高亮、缩放）；上移下移、复制、移除；40 步撤销重做；32 区块上限提示；「使用基础白模」；生成计划确认；有未保存草稿时的标记。
- 验收: 结构编辑命令的随机序列撤销重做测试；与网页版逐项对照表；三阶段截图。
- 估时: 4 天

### WC08 · 内容表单与素材
- write: `Sources/LabsDesign/Website/Options/**`、`Tests/LabsDesignTests/Website/Options/**`
- 依赖: WC01
- 参考: `WebsiteOptions.tsx`、`AssetPickerSheet.swift`（只调用，不改）
- 内容: 按槽位顺序生成字段；text / richText 字数提示；link 文字与地址校验；media 从当前项目已登记图片中选（复用素材选择器）并填写替代文字；list 增删、上下移、上下限；问题列表定位到字段。
- 验收: 每种槽位类型的编辑与校验测试；含列表嵌套的模块（如 hero.routes、footer.groups）完整编辑截图。
- 估时: 3 天

### WC09 · 持久化、版本与旧数据导入
- write: `Sources/LabsDesign/Website/Store/**`、`Sources/LabsProjectStore/Website*.swift`（只新增文件；`ProjectLayout` 常量的新增由 WC00 完成）、对应测试
- 依赖: WC00、WC01
- 内容: §3.2 文件读写（原子、`.bak`、项目只读时拒写）；版本记录、当前版本判定与恢复（恢复时把快照写回草稿，渲染中拒绝恢复）；W3 旧数据导入与导入报告；项目列表 `sectionCount`、`websiteVersion` 读取。
- 验收: 往返无损；只读项目与锁占用路径；从一份真实的网页版 `workspace.json` 副本导入并比对。
- 估时: 2–3 天

### WC10 · 集成与总验收（集成负责人）
- write: `Sources/LabsDesign/Shell.swift`、`App.swift`（路由与菜单接线）、`Projects/ProjectDetailPage.swift`（网站交付卡片）、`docs/evidence/WC10/**`
- 依赖: 全部
- 内容: 用网站画布替换 `.website` 占位页；项目详情入口；端到端：新建项目 → 基础白模 → 编排 → 填内容 → 双宽检查 → 导出 → 解压离线打开；同一草稿在网页版与原生版各导出一次，对照 ZIP 条目、`index.html`（§3.4 归一化后）、`site.css`、检查结果。
- 验收: 全量测试通过、零警告、打包成功；对照报告；三阶段与交付页实机截图。
- 估时: 2 天

## 5. 并行编排

```
第 0 批（串行）  WC00
第 1 批（并行）  WC01 · WC04 · WC09            ← WC09 先做文件读写，版本恢复等 WC01 类型
第 2 批（并行）  WC02 · WC07 · WC08            ← 都只依赖 WC01
第 3 批（并行）  WC03a · WC03b · WC03c · WC05
第 4 批          WC06 → WC10（集成负责人）
```

| 项 | 估算 |
|---|---|
| 总工作量 | 约 32–38 agent·天 |
| 3–4 个 agent 并行 | 约 2–3 周日历时间 |

建议分工：WC02 与 WC03a/b/c 共用 `HTMLNode` 和比较规则，WC02 完成后再派 WC03；WC03 三张卡可给三个 agent 并行。WC05 与 WC06 给同一个 agent 连续做。

## 6. 风险

| 风险 | 应对 |
|---|---|
| React SSR 细节（文本分隔注释、布尔属性、`style` 对象序列化、`key`）导致逐字不一致 | §3.4 归一化规则在 WC02 先定并配测试；模块卡只对归一化结果负责 |
| WKWebView 与 Chromium 的排版差异使「无横向溢出」等检查结论不同 | 以原生检查为准；WC10 对照报告列出差异；截图不做像素比对 |
| 长页整页截图 | 分段截取拼接；高度上限（如 30,000 px）以上给出提示而非静默截断 |
| 交互运行时重写后行为偏差 | WC04 逐模块脚本化断言，并与网页版同页面对照 |
| 50 套 Figma 风格数据量 | 离线导出成 `styles.json` 资源，应用内只解码一次 |
| 旧网页版素材 id 映射不全 | 导入报告列出未映射的槽位，留空而非猜测 |
| `LabsProjectStore` 写入并发 | 复用项目根目录协调锁；渲染目录先临时后改名 |

## 7. 派发给 agent 的提示词模板

```
你在 /Users/guojing/Codex/Labs Design 工作，任务是 <任务号 名称>。
1. 先读 AGENTS.md、docs/STATUS.md、docs/22-website-canvas-migration.md 的 §0–§3 与你的任务卡。
2. 只修改任务卡 write: 列出的路径；需要改 §3 契约时停下来说明，不要自行修改。
3. 源实现在 packages/modules/、packages/render/、apps/renderer/src/Website*.tsx、apps/server/src/website/（只读参考），行为以它为准；应用内不得运行 Node 或 React，不新增依赖。黄金样例只用离线脚本生成。
4. UI 文案中文、不用 emoji；只用 LabsTokens / LabsUI，二级页面走 PageScaffold。
5. 完成后：在 apps/macos 下 swift build && swift test 通过；在 docs/evidence/<任务号>/验收.md 写明做了什么、如何验证、未验证什么，附与网页版对照表；更新 docs/STATUS.md 对应行。
```
