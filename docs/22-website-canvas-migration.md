# 22 · 网站画布（原生）· 通用区块方案 v2

> 2026-12-11 第二版，取代同日第一版「34 个模块逐字移植」方案（v1 只留在 git 历史里）。
> 负责人决定（2026-12-11）：
> - 保留「白模 → 内容 → 设计 → 交付」的框架和流程。
> - 白模区块改为通用结构：区块 = 布局 + 可增删的元素。在白模里可以添加按钮等元素、修改对齐方式。
> - 左侧加一个和专业画布侧栏一样的「抽屉」（图标栏 + 浮动卡片面板），用来归档本网站相关的素材。
> - 由集成负责人总体规划和收尾，功能派给 pi 多 agent 并行完成。
>
> 本文取代 docs/15 X16 任务卡。目标读者：领取任务的 agent 和集成负责人。开工前按 AGENTS.md 读完必读文档，再读本文 §0–§4 和自己的任务卡。

## 0. 目标与边界

在原生应用中用纯 Swift 做一个网站画布：用通用区块搭单页网站，填写内容，选择风格，在 1440 / 375 两个宽度离屏渲染并检查，通过后导出静态站点 ZIP。

| 阶段 | 用户能做的事 |
|---|---|
| 白模 | 从抽屉「区块」插入区块模板，拖拽或上移下移排序，复制、移除。选中区块后可以：改对齐（左 / 中 / 右）、排列（上下 / 左右 / 横条）、媒体位置、列数、宽度、间距、背景；添加、移除、排序元素（眉题、标题、正文、按钮、图片、条目组、链接组、分隔线）；改按钮样式（主要 / 次要 / 文字链接）和标题级别。40 步撤销重做，单页最多 32 个区块。提供「使用基础白模」。 |
| 内容 | 按选中区块的元素逐项填写文案、链接、图片和替代文字；条目组可以增删、排序。图片从抽屉拖到元素上，或在字段里选择。问题列表逐项定位到元素。 |
| 设计 | 在抽屉「风格」里选站点风格（沿用网页版 53 套）。「生成」：确认后离屏渲染 1440 / 375，整页截图，跑 6 项检查，形成一个版本。查看版本、恢复版本。 |
| 交付 | 双宽渲染且检查全部通过才能导出 ZIP；导出记录；截图和导出包可以保存到素材库。 |

**抽屉**（左侧，外观和行为与专业画布侧栏一致：固定图标栏，点击展开浮动面板，再点收起，面板浮在画板上不挤压画板）：

| 图标 | 面板 | 内容 |
|---|---|---|
| 大纲 | 页面区块列表 | 默认打开；点选定位，拖拽排序，显示每块的待补问题数 |
| 区块 | 区块模板 | 按分类列出 15 个模板，点击插到选中区块之后，或拖到画板插入位 |
| 素材 | 本网站素材归档 | 分组（默认：主视觉、图标与标识、人物、产品、其它，可新增、改名）、「本页已用」、「未归档」。拖入文件即存进项目素材并归入当前分组；素材可在分组间拖动；从这里拖到图片元素或条目上即引用 |
| 参考 | 本项目的网页抓取 | 列出抓取记录的整页截图；可「存入素材」（走 CP 已有路径，`origin = capture`），存入后即可拖用 |
| 风格 | 站点风格 | 53 套风格的色块、字体与说明，搜索；选中即改草稿的风格 |

**不做**：
- 网页版 34 个模块的移植，包括签名模块、3D 画廊和带脚本的交互模块（轮播、页签）。问答用原生 `<details>`，不需要脚本。
- 导出站点里的任何 JavaScript。
- 「用 Pi 建议内容」「从参考导入」和网页版旧网站数据导入。
- 表单提交。报名类需求用按钮链接到外部报名地址。
- 用 WKWebView 承载编辑界面：白模和内容阶段的画板一律用 SwiftUI 原生绘制。WKWebView 只用于设计阶段渲染生成的 HTML、截图和检查，且只加载本地生成的文件，拦截其他一切导航（AGENTS.md SwiftUI 附加规则 3）。

## 1. 与 v1 的差异（规格修正）

| v1 | v2 |
|---|---|
| 34 个模块，各有固定槽位，HTML 与网页版逐字一致 | 15 个区块模板只是起点；区块本身是通用的「布局 + 元素」。HTML 与 CSS 由一个通用渲染器生成，不再和网页版比对 |
| 导出带 `site-runtime.js`、`site-inside.js` | 导出只有 HTML、CSS 和图片 |
| 左栏大纲 + 模块库 | 抽屉：大纲 · 区块 · 素材 · 参考 · 风格 |
| 黄金样例脚本 `tests/fixtures/website/` | 不需要。只有风格数据从 `packages/render/catalog.mjs` 离线导出一次成 `styles.json` |
| 预估 32–38 agent·天 | 预估约 18–22 agent·天 |

## 2. 决策

| 编号 | 决策 | 状态 |
|---|---|---|
| W0 | 通用区块：区块 = `BlockLayout` + `[BlockElement]`；模板只决定初始布局与元素 | 负责人决定 2026-12-11 |
| W1 | 新 target：`LabsWebsiteCore`（模型、模板、编辑命令、校验、风格；只用 Foundation），`LabsWebsiteRender`（HTML / CSS 生成；只用 Foundation）。WebKit 渲染检查、ZIP、存储与页面放 `LabsDesign/Website/` | 集成负责人定 |
| W2 | 数据存项目文件夹内（§3.6，docs/04 §15） | 负责人已确认 2026-12-11 |
| W3 | 白模与内容阶段的画板用 SwiftUI 原生绘制，元素可点选、可接收拖放；设计阶段显示 WKWebView 的渲染截图与只读互动预览 | 集成负责人定 |
| W4 | 素材归档用 `AssetRecord.tags`：标签 `网站分组:<分组名>`；分组顺序存在草稿的 `assetGroups`。不新增素材字段 | 集成负责人定 |
| W5 | ZIP 复用 `LabsWebCapture.ZipWriter`（CP4 已实现、已测），不调用外部命令 | 集成负责人定 |
| W6 | 字体不下载、不内嵌：风格字体写进 `font-family`，后接系统字体回退 | 集成负责人定 |

## 3. 契约（WC00 落地，代码为准）

```
apps/macos/
  Package.swift                               WC00
  Sources/
    LabsWebsiteCore/
      Contracts.swift                         WC00：模型、编辑命令、协议、上限
      SiteStyles.swift + Resources/styles.json  WC00：53 套风格
      BlockPresets.swift                      WC01（WC00 放空壳）
      WebsiteEditor.swift                     WC01（WC00 放空壳）
      WebsiteValidation.swift                 WC01（WC00 放空壳）
    LabsWebsiteRender/
      Contracts.swift                         WC00
      SiteBuilder.swift                       WC02（WC00 放空壳）
    LabsDesign/Website/
      WebsiteContracts.swift                  WC00：渲染、导出、存储、素材的协议
      WebsiteCanvasModel.swift                WC00b（集成负责人，第 2 批开工前）
      Render/  Export/                        WC03
      Store/                                  WC04
      Canvas/  Artboard/  Inspector/Structure/  WC05
      Drawer/                                 WC06
      Inspector/Content/  Design/  Delivery/  WC07
      Preview/                                现有界面预览，WC10 删除
  Tests/
    LabsWebsiteCoreTests/  LabsWebsiteRenderTests/  LabsDesignTests/Website/<卡号>/
```

依赖方向：`LabsDesign → LabsWebsiteRender → LabsWebsiteCore`；`LabsDesign → LabsProjectStore / LabsWebCapture`。两个网站 target 不依赖 AppKit、SwiftUI、WebKit 与网络。资源读取沿用 CP7 的做法：打包后先找 `Bundle.main.resourceURL` 下的 `LabsDesign_<Target>.bundle`，找不到再用 `Bundle.module`。

### 3.1 草稿模型

```swift
WebsiteDraft   { schemaVersion = 1, style: String?, blocks: [WebsiteBlock] (≤ 32), assetGroups: [String], updatedAt }
WebsiteBlock   { id "blk_xxxxxxxx", preset, name, layout: BlockLayout, elements: [BlockElement] (≤ 24) }
BlockLayout    { arrangement: stack | split | bar, align: leading | center | trailing,
                 mediaSide: start | end, columns: 1…6, width: narrow | regular | wide | full,
                 spacing: compact | regular | spacious, surface: plain | muted | inverse | accent }
BlockElement   { id "el_xxxxxxxx", kind, variant, text, href, asset?, alt, display?, items: [ElementItem] (≤ 12) }
ElementKind    eyebrow | heading | text | button | image | items | links | divider
ElementItem    { id "itm_xxxxxxxx", title, text, meta, href, asset?, alt }
ItemsDisplay   cards | list | metrics | steps | logos | faq | gallery
```

- `variant`：标题 `h1/h2/h3`；按钮 `primary/secondary/link`；正文 `body/lead/quote/small`；其余为空。
- `asset` 一律写 `asset:<项目ID>/<素材ID>`（docs/04 §11.5），只引用当前项目素材。
- `style` 为空时跟随项目风格；项目风格不在 53 套里时用 `editorial`。
- 上限与长度：区块 32、元素 24、条目 12、链接 8；标题 120 字、正文 2000 字、按钮与链接文字 24 字、条目各字段 400 字、`href` ≤ 2048，只能是 `http(s):`、`mailto:`、`tel:` 或 `#锚点`。

### 3.2 区块模板（WC01）

15 个，分 6 类，每个给出默认布局与元素（文案为空，白模显示占位）：

| 分类 | 模板 id · 名称 | 默认 |
|---|---|---|
| 导航与页脚 | `nav` 导航栏 · `footer` 页脚 | bar；标题(品牌) + 链接组 + 按钮 / 链接组 + 小字正文 |
| 首屏 | `hero-center` 居中首屏 · `hero-split` 图文首屏 | stack 居中 / split 媒体在后；眉题、h1、导语、主按钮、次按钮、(图片) |
| 内容 | `split` 图文并列 · `text` 纯文本 · `cards` 卡片组 · `list` 图文列表 · `gallery` 图片墙 | split / stack narrow / 3 列 cards / list / 3 列 gallery |
| 数据与流程 | `metrics` 关键数据 · `steps` 步骤流程 | 4 列 metrics / 4 列 steps |
| 信任 | `logos` 标识墙 · `quote` 引言 | 居中 logos / 居中 quote 正文 + 眉题署名 |
| 转化 | `faq` 常见问题 · `cta` 行动引导 | narrow faq / 居中 inverse 背景，h2 + 正文 + 主按钮 |

「使用基础白模」= nav、hero-split、metrics、steps、faq、cta、footer。

### 3.3 编辑命令（WC01）

`WebsiteEdit` 枚举涵盖：插入（模板，位置）、复制、移除、移动、改名区块；设置布局；添加（种类，位置）、移除、移动、更新元素；添加、移除、移动、更新条目；设置风格；设置素材分组；整体替换区块（基础白模、恢复版本）。

`WebsiteEditor.apply(_:to:)` 是纯函数：越界和超上限抛 `WebsiteEditError`，带中文文案，草稿不变。它返回编辑后建议的选中项，ID 由注入的生成器产生，测试可以复现。撤销重做由界面模型按整份草稿快照实现（40 步），不在 Core 里。

### 3.4 校验（WC01）

`WebsiteValidation.issues(_:availableAssets:)` 返回 `[WebsiteIssue]`，每条带区块、元素、条目定位，以及 `error` 或 `warning` 级别与中文文案。

- **error**（存在时不能生成）：
  - 区块没有任何有内容的元素；
  - 标题为空；
  - 按钮有文字没链接，或有链接没文字；
  - 链接格式不对；
  - 图片引用不在当前项目；
  - 条目组里条目全空；
  - 长度超限。
- **warning**：
  - 图片缺替代文字；
  - `split` 排列没有图片；
  - 导航没有链接。

### 3.5 渲染（WC02 生成 HTML，WC03 检查）

- `SiteBuilder.files(draft:style:projectName:resolveAsset:)` → `SiteFiles { html, css, assets: [SiteAssetFile] }`。
  - 用 `HTMLNode` 树统一转义和序列化，渲染代码不得拼接未转义的字符串。
  - 空元素不输出，所以导出物里不会有白模残留。
  - 每个区块输出 `<section data-block="<id>" data-preset="<preset>">`。
  - 风格变成 CSS 变量，布局和元素由一套通用 CSS 实现，375 宽时 `split` 改为上下排列、多列改为 1–2 列。
  - 图片按 `assets/<素材ID>.<ext>` 写入。
- WC03 `WebsiteRendering`：
  - 离屏 WKWebView，`.nonPersistent()` 数据存储，自定义 scheme 只回应渲染目录内的文件。
  - 每个宽度：加载 → 等图片解码 → 整页截图（超过单张上限时分段拼接，高度上限 16384 px）→ 执行检查脚本。
  - 6 项检查：
    1. 内容完整（无 error 级问题）；
    2. 所有区块已渲染（每个 `data-block` 高度大于 0）；
    3. 无运行错误（`window.onerror` 与 `console.error` 钩子）；
    4. 无横向溢出；
    5. 图片与资源可加载；
    6. 无占位残留（页面里不出现 `data-placeholder`）。

### 3.6 项目文件夹内的文件（docs/04 §15，已确认）

| 路径 | 内容 | 写入 |
|---|---|---|
| `.labs/website.json` | `WebsiteDraft` | 原子写入，保留上一版 `.bak` |
| `.labs/website-versions.json` | `[WebsiteVersionRecord]`：`id`、`version`、`runID`、`createdAt`、`style`、`blockCount`、`widths`、`checks`、`folder`、`snapshot`（当时的草稿） | 渲染成功后追加；`current` 不落盘，由「快照与当前草稿的区块和风格是否相同」算出 |
| `产出/网站/v<N>-<runID>/` | `index.html`、`css/site.css`、`assets/`、`preview-1440.png`、`preview-375.png`、`manifest.json`（版本记录，不含快照） | 先写 `.render-<runID>` 临时目录，完成后整体改名；失败则删除临时目录 |
| `导出/<项目名>-网站-v<N>.zip` | `index.html`、`css/site.css`、`assets/…` | 先写 `.` 开头的临时文件再改名 |
| `.labs/website-exports.json` | `[WebsiteExportRecord]`：`id`、`version`、`at`、`file`、`status`（`ok` / `blocked`）、`error` | 每次导出追加 |

素材归档：`AssetCollection.setTags` 写入或移除 `网站分组:<名>` 标签，其他标签保留。分组改名时批量改标签；删除分组时只去掉标签，不删素材。

### 3.7 界面模型（WC00b，集成负责人在第 2 批前写好）

`@MainActor final class WebsiteCanvasModel: ObservableObject`，WC05、WC06、WC07 都只通过它读写：

- **项目**：根目录、ID、是否可写。
- **草稿与编辑**：`draft`；`apply(_:)`，含 40 步撤销重做、自动保存（防抖 0.8 秒）和错误提示。
- **阶段与选择**：`stage`；`selection`（区块、元素、条目）。
- **视图**：`viewport`（1440 / 375）、`zoom`、`drawer`（当前展开的抽屉面板）。
- **校验、渲染与版本**：`issues`、`versions`、`renderState`；`generate()`、`restore(_:)`、`export(_:)`。

各卡不得修改这个文件。需要新状态或新方法时，停下来向集成负责人提出。

**拖放约定**：
- 素材拖出时载荷是纯文本 `asset:<项目ID>/<素材ID>`；
- 模板拖出时载荷是 `labs-website-preset:<模板id>`；
- 画板接收这两种载荷；大纲只接收模板载荷（插入到落点）和大纲内部的区块排序，不接收素材（2026-12-11 修订，WC06 提出）。

**素材分组不进撤销历史**（2026-12-11 修订，WC06 提出）：分组改名、删除会改磁盘上的素材标签，撤销无法同步恢复。
- 分组只经模型的 `addAssetGroup`、`setAssetGroups`、`renameAssetGroup`、`removeAssetGroup` 修改，不用 `apply(.setAssetGroups)`；
- 撤销、重做和恢复版本都保留当前分组。

## 4. 任务卡

通用要求：
- 遵守 AGENTS.md：中文文案、无 emoji、只用 LabsTokens / LabsUI、不加依赖、不碰源项目与 SpaceDesign。
- 只写本卡 `write:` 列出的范围；需要改 §3 契约时停下来说明。
- 交付时写 `docs/evidence/<卡号>/验收.md`：做了什么、怎么验证的、没验证什么，界面卡附截图。
- 不改 `docs/STATUS.md`，由集成负责人统一登记。

### WC00 · 工程骨架与契约（集成负责人，已做）
- write: `Package.swift`；两个 target 的 `Contracts.swift`、空壳文件与 `Resources/styles.json`；`LabsDesign/Website/WebsiteContracts.swift`；测试 target 占位；docs/04 §15；本文。
- 验收: `swift build`；新测试 target 可运行；应用照常启动。

### WC01 · Core：模板、编辑命令、校验
- write: `Sources/LabsWebsiteCore/{BlockPresets,WebsiteEditor,WebsiteValidation}.swift` 及同目录新增文件（不改 `Contracts.swift`、`SiteStyles.swift`）、`Tests/LabsWebsiteCoreTests/**`。
- 内容: §3.2 全部模板与基础白模；§3.3 全部命令与上限；§3.4 全部规则；按元素种类给默认 `variant` 与默认条目数。
- 验收:
  - 每个命令的正常与越界用例；
  - 随机 500 步命令序列不破坏不变量（ID 唯一、上限、引用有效）；
  - 校验用例不少于 30 条；
  - 15 个模板生成的区块全部通过结构检查。
- 估时: 2–3 天

### WC02 · Render：HTML 与 CSS 生成
- write: `Sources/LabsWebsiteRender/**`（不改 `Contracts.swift`）、`Tests/LabsWebsiteRenderTests/**`、`docs/22a-website-layout.md`（布局规则表：每种排列、对齐、条目展示在 1440 与 375 下的尺寸与间距，WC05 原生画板照此绘制）。
- 内容: `HTMLNode` 与转义；`SiteBuilder`；通用 CSS，覆盖 3 种排列 × 3 种对齐 × 7 种条目展示 × 4 种背景，以及 375 宽的响应式规则；风格变量表，写明 53 套风格令牌到网站字号、间距、圆角的换算；`<details>` 问答；图片资源收集。
- 验收:
  - 转义用例，覆盖 `<>&"'` 与 `</script>`；
  - 15 个模板 × 2 套风格生成的 HTML 结构断言；
  - 空元素不输出；
  - 输出可重复（同输入逐字相同）；
  - 附一个离线生成的示例站点目录，用 Safari 打开截图放入证据。
- 估时: 3 天

### WC03 · 双宽渲染检查与 ZIP
- write: `Sources/LabsDesign/Website/Render/**`、`Sources/LabsDesign/Website/Export/**`、`Tests/LabsDesignTests/Website/WC03/**`。
- 参考: `LabsWebCapture` 的离屏 WKWebView、分段截图与 `ZipWriter`（只读、只调用公开接口；需要的私有逻辑复制进本卡目录并注明来源）。
- 内容: §3.5 的 `WebsiteRendering` 实现；`WebsitePipeline`（校验 → `SiteBuilder` → 写临时目录 → 双宽渲染检查 → 交给 `WebsiteStoring` 提交版本，同一项目同时只允许一次）；`WebsiteExporting`（导出门禁：缺宽度、检查未全过、证据缺失时拒绝，并写 `blocked` 记录）。
- 验收:
  - 6 项检查各有一个故意失败的用例；
  - 外部请求被拦截并判为失败；
  - 截图高度与页面一致；
  - 连续渲染 10 次后离屏视图全部释放；
  - ZIP 用 `unzip -t` 和 `ditto -x -k` 都能解开。
- 估时: 3 天

### WC04 · 存储与版本
- write: `Sources/LabsDesign/Website/Store/**`、`Tests/LabsDesignTests/Website/WC04/**`。
- 内容: §3.6 全部文件的读写（原子写入、`.bak`、项目只读时拒写、未知字段忽略、`schemaVersion` 高于支持版本时只读）；版本追加与恢复（恢复时把快照写回草稿）；导出记录；素材分组标签的批量改名与删除（调用 `AssetCollection`）；项目列表需要的 `blockCount`、`websiteVersion` 读取。
- 验收:
  - 往返无损；
  - 草稿损坏时从 `.bak` 恢复；
  - 只读项目与加锁路径；
  - 分组改名与删除只动 `网站分组:` 标签。
- 估时: 2 天

### WC05 · 画布页、画板与白模编辑
- write: `Sources/LabsDesign/Website/{Canvas,Artboard,Inspector/Structure}/**`、`Tests/LabsDesignTests/Website/WC05/**`。
- 参考: `Website/Preview/`（现有界面预览的版式）；专业画布 `Graph/CanvasPage.swift`、`Panels/CanvasToolbar.swift`。
- 内容:
  - **页头**：项目选择沿用网页抓取页的做法；阶段切换；撤销重做；区块计数；有未保存时的标记。
  - **画板**：SwiftUI 原生绘制区块，1440 / 375 两种宽度，缩放与适应窗口。区块和元素可点选，悬停显示边框，插入位高亮。接收 §3.7 的两种拖放载荷。白模时元素画成灰色占位，内容阶段显示真实文字与图片缩略。
  - **白模检查器**：区块布局各项控件，其中对齐用左 / 中 / 右三段图标。元素列表可添加（菜单列出 8 种元素）、移除、拖动排序；选中元素后可改 `variant`。区块可上移、下移、复制、移除。
  - 键盘：删除键移除选中项，⌘D 复制，⌘Z / ⇧⌘Z 撤销重做。
- 验收:
  - 白模的布局与元素操作都有单测，经 `WebsiteCanvasModel` 驱动；
  - 离屏快照：白模桌面、白模移动、元素选中、插入位，四张图放入证据。
- 估时: 4 天

### WC06 · 抽屉与素材归档
- write: `Sources/LabsDesign/Website/Drawer/**`、`Tests/LabsDesignTests/Website/WC06/**`。
- 参考: `Graph/Panels/CanvasSidebar.swift`。图标栏和面板宽度用同一组令牌（`canvasRailWidth`、`canvasPanelWidth`、`canvasPanelSlide`），外观一致；不改专业画布的文件。
- 内容:
  - §0 抽屉五个面板；
  - 素材面板：分组新建、改名、删除，「本页已用」「未归档」；拖入文件存入项目素材（`origin = upload`）并打上当前分组标签；分组间拖动；缩略图后台解码。
  - 参考面板：读 `CaptureStore.list(.project)`，截图缩略，「存入素材」。
  - 风格面板：53 套风格，搜索、色块、字体名，选中后执行设置风格。
  - 区块面板：分类、搜索，点击插入或拖出。
- 验收:
  - 分组标签读写、拖入文件存素材、引用载荷都有单测；
  - 离屏快照：五个面板各一张。
- 估时: 3 天

### WC07 · 内容检查器、设计阶段与交付页
- write: `Sources/LabsDesign/Website/{Inspector/Content,Design,Delivery}/**`、`Tests/LabsDesignTests/Website/WC07/**`。
- 参考: `Website/Preview/` 中内容表单、检查报告、设计版本与交付页的版式。图片选择器由本卡基于 `model.images` 自己实现，只列当前项目图片；不用共享的 `AssetPickerSheet`，它能浏览其他项目（2026-12-11 修订）。
- 内容:
  - **内容检查器**：按选中区块的元素顺序生成字段；字数提示；链接校验；图片选择与替代文字；条目增删排序；问题列表点击定位。
  - **设计阶段**：「确认生成」弹层列出区块数、风格和两种宽度；渲染进度；渲染截图在画板区域显示，可切换宽度；只读互动预览，外链交给系统浏览器前先确认；检查报告；版本列表与恢复。
  - **交付页**：用 `PageScaffold`；导出按钮受门禁控制（`exportable`：两个宽度各 6 项检查齐全且全部通过，2026-12-11 收紧；原因用 `exportBlockers` 显示）；导出记录；「在访达中显示」；「保存截图到素材库」。
- 验收:
  - 字段生成与校验定位的单测；
  - 离屏快照：内容表单、生成确认、检查报告、版本、交付页。
- 估时: 3 天

### WC10 · 集成与总验收（集成负责人）
- write: `Shell.swift`、`App.swift`（路由接线）、删除 `Website/Preview/` 与它的快照测试、`Projects/ProjectDetailPage.swift`（网站入口）、`docs/evidence/WC10/**`、`docs/STATUS.md`。
- 内容: 端到端走一遍：新建项目 → 基础白模 → 加按钮、改对齐 → 拖入素材并归档 → 填内容 → 选风格 → 生成 → 导出 → 解压后离线打开。
- 验收: 全量测试通过、零警告；打包成功（不公证）；各阶段实机截图。

## 5. 并行编排

```
第 0 批（集成负责人）  WC00
第 1 批（并行）        WC01 · WC02 · WC03 · WC04   ← 都只依赖 WC00 的契约
集成负责人             合入第 1 批，写 WC00b WebsiteCanvasModel
第 2 批（并行）        WC05 · WC06 · WC07          ← 都通过 WebsiteCanvasModel 读写
第 3 批（集成负责人）  WC10
```

WC03 在 WC02 合入前用手写的 HTML 夹具测试，不等 WC02。WC05、WC06、WC07 的目录互不重叠；共享状态只在 `WebsiteCanvasModel` 里。

## 6. 风险

| 风险 | 应对 |
|---|---|
| 原生画板与 HTML 布局不一致，白模和设计结果看起来不同 | 白模定位为示意；两边按同一张布局规则表实现（WC02 写进 `docs/22a-website-layout.md`，WC05 照做）；WC10 对照截图 |
| 通用区块自由度大，生成的页面质量参差 | 模板给出合理默认；校验给出 warning；风格令牌统一节奏 |
| WKWebView 长页截图 | 分段截图拼接，16384 px 上限，超出给出提示 |
| 三张界面卡同时改动共享状态 | 只通过 `WebsiteCanvasModel` 读写；该文件由集成负责人独占 |
| 素材标签与其他功能冲突 | 只读写 `网站分组:` 前缀的标签 |

## 7. v3 修订：抽屉按阶段、网页来源与白模初稿（2026-12-11 负责人决定）

### 7.1 决定

- 去掉大纲面板。抽屉图标栏随阶段变化（§7.2）。
- 「参考」改为网站画布自己的**网页来源**：用户输入网址直接采集，可以在一开始就「从网页开始」。产品上与侧栏「网页抓取」独立：不读抓取记录、不写 `抓取/`；底层复用 `LabsWebCapture` 的抓取引擎，只抓 1440 宽度。
- 采集产出四类素材：**文案、图标、静态图片、配色**，都进素材面板；另产出分段结构，用来**推断白模初稿**（并把文案填进去）。
- 来源存在项目的 `.labs/website-sources/<id>/`（docs/04 §16）。图片和图标被用到区块里时才存进项目素材库。

### 7.2 抽屉

| 阶段 | 图标栏（顺序） | 进入时展开 |
|---|---|---|
| 白模 | 模块 · 参考 | 模块 |
| 内容 | 素材 · 参考 | 素材 |
| 设计 | 风格 · 素材 | 风格 |
| 交付 | 无抽屉 | — |

- **模块**（原「区块」面板）：按分类列出全部 15 个模板，供搭建；点击插入、可拖到画板；「使用基础白模」。
- **参考**：网址输入 + 「采集」；进度（打开网页 → 抓取页面 → 提取素材 → 保存来源），可取消；来源卡片（缩略图、标题、域名、时间、四类数量、提醒）；每张卡片可「生成白模初稿」（已有区块时先确认替换，一步可撤销）、在素材面板里查看、删除。
- **素材**：顶部分段切换「文案 · 图标 · 图片 · 配色」，可按来源筛选（全部来源 / 某一来源）。
  - 文案：按角色分组（标题、正文、按钮、链接、导航、说明），可搜索；拖到画板文字元素上替换文字，按钮与链接带上来源链接。
  - 图标、图片：网格；拖到画板图片位置或条目上，先存进项目素材再填引用。图片页另含项目里已有的图片（沿用 WC06 的分组归档）。
  - 配色：每个来源一组色块（角色、HEX、占比），点击复制 HEX。设计阶段另有「找最接近的风格」：按色差列出 3 套最接近的站点风格，点击即 `.setStyle`。
- **风格**：同 WC06。

v3.1（WC16）：抽屉默认收起，打开或切换项目时也收起；切换阶段时保留收起状态或仍可用的已展开面板，不可用时改为新阶段的第一个面板，交付阶段收起。用户主动打开面板的操作不变。

### 7.3 分段结构（提取器给出，推断器使用）

`SourceSection`：`index`、`tag`、`hint`（navigation / hero / footer / content）、`top`、`height`、`background`、本段内按阅读顺序的 `headings`、`texts`、`buttons`、`links`、`images`、`icons`（均为素材 id）、`repeats`（一行内结构相同的兄弟节点数，如 3 张卡片记 3）、`align`、`mediaSide`。

### 7.4 拖放

载荷 `labs-website-source:<来源id>/<text|icon|image|color>/<条目id 或 #RRGGBB>`（`WebsiteDragPayload.source`）。画板接收（集成负责人实现，`WebsiteCanvasDrop`）：文案 → 眉题 / 标题 / 正文 / 按钮 / 链接条目 / 普通条目标题；图片与图标 → 图片元素、条目、区块；配色不接收。只在白模与内容阶段接收。

v3.2（WC17）：白模区块排序与模块拖入改用工作区手势，显示固定大小的浮动标签及插入线，靠近画板上下边缘自动滚动；内容、设计不开放结构拖动，素材仍走系统纯文本拖放。

### 7.5 任务卡

| 卡 | 内容 | 写作用域 | 依赖 |
|---|---|---|---|
| WC11 契约（集成负责人，已做） | `SourceContracts.swift`、应用层来源协议、模型来源方法、抽屉按阶段、画板来源拖放、docs/04 §16 | — | — |
| WC12 来源采集与提取 | `WebsiteSourceExtractor`（figma-import → 四类素材 + 分段）、`FileWebsiteSourceStore`、`WKWebsiteSourceCapturer` | `LabsWebsiteCore/Sources/**`、`LabsDesign/Website/Sources/**`、对应测试与证据 | WC11 |
| WC13 白模初稿推断 | `WebsiteWireframeInferrer`：分段 → 15 个模板之一，填文案、链接与待填图片 | `LabsWebsiteCore/Inference/**`、对应测试与证据 | WC11 |
| WC14 抽屉改版与开始页 | 按阶段的图标栏、模块 / 参考 / 素材四分页 / 配色与最近风格；空白草稿的开始页 | `LabsDesign/Website/Drawer/**`、`LabsDesign/Website/Start/**`、对应测试与证据 | WC11 |
| WC15 集成（集成负责人） | 接线、真实站点联调、打包 | — | WC12–14 |

WC12、WC13、WC14 并行；WC13 与 WC14 用手写的来源替身测试，不等 WC12。

## 8. v4 修订：AI 助手（本机 pi；2026-12-11 负责人决定）

负责人决定把网页版「用 Pi 建议内容」迁入原生 app，并扩展为：

1. **生成白模与内容**：写一句简述（可选一个采集的网页作参考、可写补充要求），pi 生成整页区块并填好文案；预览后采用，替换当前全部区块，一步可撤销，回到白模。
2. **填写内容**：保留当前区块结构（全部或所选区块），pi 填写 / 改写文字字段；预览逐项改动（原文 → 新文）后采用，一步可撤销，停在内容阶段。
3. **从采集的网页提取内容**：以上两件事都可指定一个「来源」（§7 的网站来源），pi 从来源文案中提取、改写；图片只能引用来源里已有的图片 / 图标 id，采用时存入项目素材（同「生成白模初稿」）。

### 8.1 决策

| # | 决策 |
|---|---|
| A1 | 调用本机已安装、已登录的 `pi` 命令（与网页版 `apps/server/src/website/pi.mjs` 相同）：`--print --mode json --no-session --no-tools --no-extensions --no-skills --no-mcp --no-prompt-templates --no-context-files --no-themes --no-approve --offline --thinking off --system-prompt …`，用户消息经标准输入传入；app 不打包 Node 或 pi，只调用外部命令（不属于「Node 侧车」）。查找顺序：`LABS_PI_BINARY` → PATH → `~/.local/bin` → `/opt/homebrew/bin` → `/usr/local/bin` → `~/.nvm/versions/node/*/bin`（新版本优先）；运行时 PATH 前置 pi 所在目录（pi 依赖同目录的 node）。 |
| A2 | 系统提示词约束：只返回一个 JSON 对象；不得捏造组织名、评价、数字、联系方式、价格；没有来源依据的链接留空；图片只能引用来源 id；语言跟随简述 / 来源。解析器兜底校验，越界整次失败，不做部分采用。 |
| A3 | 结果先进入预览（`agentSuggestion`），用户采用才改草稿；采用是一次 `.replaceBlocks`，一步撤销。 |
| A4 | 超时：生成 180 秒、填写 120 秒；可取消（结束 pi 进程）；输出上限 2 MB；临时工作目录用完即删。 |
| A5 | 模型：默认用 pi 的默认模型；界面可选填模型名（`agentModel`，只允许 `[A-Za-z0-9_.:/-]`，≤180 字）。不读取 pi 的凭据文件。 |
| A6 | 不新增数据字段：简述与补充要求不落盘；草稿与 docs/04 §15 不变。 |

### 8.2 契约（WC18，集成负责人，已落地）

- `LabsWebsiteCore/AgentContracts.swift`：`WebsiteAgentTask`（`.generate(brief:)` / `.fill(blocks:)`）、`WebsiteAgentRequest`、`WebsiteAgentSource`、`WebsiteAgentPrompt`、`WebsiteAgentChange`、`WebsiteAgentResult`（含 `pendingImages`，键同 `WebsiteInference`）、`WebsiteAgentError`（中文原因）、`protocol WebsiteAgentPlanning`（`prompt(for:)` / `parse(…)`）、`WebsiteAgentLimits`。
- `LabsDesign/Website/WebsiteContracts.swift`：`WebsiteAgentReply`、`protocol WebsiteAgentRunning.run(_:model:timeout:)`。
- `WebsiteCanvasModel`：`canUseAgent`、`agentState`（idle / running(task) / failed）、`agentSuggestion`、`agentModel`、`askAgent(_:instructions:sourceID:)`、`applyAgentSuggestion()`、`discardAgentSuggestion()`、`cancelAgent()`、`clearAgentFailure()`；打开 / 关闭项目时取消并清空。契约测试 `Tests/LabsDesignTests/Website/WC18/`。

### 8.3 任务卡

| 卡 | 内容 | 写作用域 | 依赖 |
|---|---|---|---|
| WC19 提示词与解析 | `WebsiteAgentPlanner`：请求校验、提示词（含来源文案裁剪）、回答 JSON 解析与校验、生成区块 / 填写改动 | `LabsWebsiteCore/Agent/**`、`Tests/LabsWebsiteCoreTests/WC19/**`、`docs/evidence/WC19/**` | WC18 |
| WC20 pi 运行器 | `PiAgentRunner`：查找 pi、启动进程、读 JSON 事件流、超时 / 取消 / 错误归类 | `LabsDesign/Website/Agent/**`、`Tests/LabsDesignTests/Website/WC20/**`、`docs/evidence/WC20/**` | WC18 |
| WC21 界面 | 开始页「用 AI 生成」、白模「AI 生成白模」、内容阶段「AI 填写内容」、参考卡片「用 AI 提取内容」、运行中 / 失败 / 预览与采用 | `LabsDesign/Website/AgentUI/**`，以及 `Start/**`、`Drawer/WebsiteReferencesPanel.swift`、`Inspector/Content/**`、`Canvas/WebsiteCanvasPage.swift` 的挂载点；`Tests/LabsDesignTests/Website/WC21/**`、`docs/evidence/WC21/**` | WC18 |
| WC22 集成（集成负责人） | `WebsitePage` 接线、真实 pi 联调、打包 | — | WC19–21 |

WC19、WC20、WC21 并行；WC21 用替身规划器与运行器测试。

## 9. WC25 · 同一份页面的四个阶段（2026-12-13）

本节更新 §0 的生成步骤、§3.6 的版本匹配及 §7.4 的内容拖动限制。草稿 v2 见 docs/04 §15.1。

1. 白模可从活动报名页或作品展示页起稿，页内链接使用目标区块 ID。用户自行填写报名和联系地址。复制区块时更新自引用。删除被引用区块时提示哪些区块需要修正。
2. 内容阶段也可拖动区块、上下移动和调整布局，新增模板仍在白模进行。字段修改合并写入，切阶段和提交前收集有效编辑，未提交的非法输入阻止存版。卡片、数据、步骤、列表、图片墙、标识和问答保留各自可见字段，切回可恢复。
3. 设计默认使用受控本地 HTML 预览。切换 1440、768、375 宽度、修改样式和布局时无需生成版本。页面脚本关闭，只在隔离环境读取点击位置和定位区块。通过操作区可对比内置方案和本机 pi 的三套布局，也可在双宽下查看历史截图。AI 仅收到手填要求、区块 ID、模板和元素种类及字数等结构信息。回复须严格匹配请求范围，禁止用其覆盖文案、图片或链接。采用整页或当前区块后可一步撤销。
4. 保存版本生成 1440 和 375 的双宽截图。校验会检查失效锚点、缺失链接、图片墙缺图与问答不完整。ZIP 导出时重新核对快照对应的 HTML、CSS、图片清单和文件内容。静态站点不提供报名后台或邮件投递服务，外链业务仍需站点负责人确认。

## 10. WC26 · 先看设计，后台补写（2026-12-13）

根据用户要求更新第 9 节第 2 至 4 项。内容阶段将缺项提示收进「全页检查」。切到设计会提交有效输入，保留尚未通过格式检查的编辑。只要已有区块，就可以预览、改版式、比较方案和保存双宽设计稿。

设计页使用本机 pi 的所选模型自动补写可见的空白文字。请求包含项目名、区块名称与 ID、模板、已有文案节选和空白字段编号，不附带图片文件、素材引用或已有链接的目标地址。模型服务由本机配置决定。仅接受本页其他区块的锚点作为新链接。没有可靠信息的数字、价格和联系方式可以留空。手动生成整页和版式提案仍需用户采用。

返回时按区块、元素、条目 ID 合并，只写仍然为空、没有手工输入且类型仍匹配的字段。整次补写可一步撤销。切换项目、离开设计或恢复版本后旧请求失效。可以点设计工具栏的「AI 补写空白」重试。自动补写失败不会弹窗。对比方案同步显示新文案，仅在结构或视觉设置发生变化时需要重新对比。

保存按点击时的草稿生成 1440 和 375 两张截图。此后补写改变了草稿时，原截图仍在「设计版本」中。未填目标的按钮在设计稿中保留外观，不能点击。缺项版本的内容检查记为未通过，可查看截图。正式静态网站 ZIP 继续核对当前内容、双宽检查和文件一致性。

「图文首屏」采用左右布局且未选图片时，预览与导出使用跟随主题色的 CSS 几何装饰。选图后使用原图。仅在整个区块没有可显示内容时保留可供点选的预览区域。数字和时间专用字段不自动补写，生成文字包含现有文案与项目名中未出现的数字串时跳过该字段。文字的事实准确性仍需人工核对。

## 11. WC29 · 设计页内发布（2026-12-13）

按用户确认的界面调整，阶段栏只保留「白模」「内容」「设计」。原「交付与导出」改为设计页右上角「发布」弹窗。点击发布不切换阶段，不发起上传，不自动创建版本。关闭或按 Esc 后保留当前设计、区块选择和预览宽度。

没有匹配的版本时可在弹窗内保存当前草稿，完成双宽检查后展示截图和结果。未通过交付检查的版本仍可保存截图。ZIP 继续核对当前草稿、内容、链接、文件与双宽检查，导出至项目的「导出」目录。

## 12. WC31 · 设计页 Pi 对话（2026-12-13）

设计右栏默认打开「Pi 对话」。输入要求后点「发送」或按 ⌘ Return。默认修改整页，点选预览区块后可打开「只改」来限制编辑范围。「手动调整」保留原检查器、样式、布局、检查与版本入口。新对话清空本次记录，保留页面。

发送时通过本机 pi 调用选定模型，传入项目名、区块顺序、风格、当前范围的可见文案与布局、最近十条消息摘录和本次要求。素材引用和外链目标字段用标记代替，不附图片文件。模型可能由外部服务提供。画布不将对话写入项目，重新打开项目会重置对话。

整页允许修改主题与外观、用模板新增区块、移动或移除区块、调整布局、裁切、文案及页内链接。选区模式仅可修改该区块的布局、名称及内容。Pi 只提交结构化修改，不执行生成代码。应用前检查范围、字段与链接，移除区块需单独确认。等待期间修改草稿会阻止旧回复覆盖新内容。支持停止、重试和撤销。

每次有效修改进入同一份网站草稿与撤销历史，右栏显示本次实际变化，预览同步更新。保存版本与发布继续使用原有双宽检查。
