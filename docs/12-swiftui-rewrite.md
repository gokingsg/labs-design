# 12 · SwiftUI 改写方案(原生外壳)

> 决策背景:2026-12-02,负责人要求把现有 Electron/Web 应用改写为与 SpaceDesign 同款的 SwiftUI 应用,仅服务 macOS 上的设计师;要求尽量用 RE 结果还原 SpaceDesign 的界面与层级逻辑,并统一各二级页面风格。
> 本方案给出:可行性判断、目标架构、页面层级映射、二级页面统一规范、设计令牌、分阶段计划、风险与待决策项。

> **2026-12-02 修订:负责人选择纯 Swift 架构。本文 §1 的"混合架构"结论与 §10 待决策项作废,以 [14-pure-swift-plan.md](14-pure-swift-plan.md) 与 [15-pure-swift-tasks.md](15-pure-swift-tasks.md) 为准; §4–§7 的层级、组件映射与设计令牌继续有效。**

## 1. 结论(先看这个)

**可行,但不建议"纯 Swift 重写一切"。** 推荐路线:

> **SwiftUI 原生外壳(窗口、侧栏、工具栏、全部二级页面)+ 现有 Node 服务作为 .app 内嵌侧车(保留 Alpha 代理、抓取、存储、导出)+ 画布类页面用 WKWebView 原样承载(节点画布、应用库、网站画布)。**

理由:

1. 现有产品的核心资产是**业务逻辑**(Node 服务 4 个域:projects/assets/captures/team/alpha/canvas-jobs),不是渲染层。重写服务端收益低、风险高。
2. `node-canvas`(React Flow)与网站画布是重度 Web 交互,原生重写等于重做一个 Figma 级编辑器,工期以月计且体验未必更好;SpaceDesign 自身也是"原生外壳 + WKWebView 承载网页内容"的架构。
3. 二级页面(项目、文档、素材、风格、任务、日历、设置、账号)是表单/列表/详情,原生实现收益最大:性能、菜单、快捷键、`Settings` 窗口、`sheet`、系统外观、无障碍。
4. 设计令牌已经存在(`apps/renderer/src/theme.css` + `system.css`,源自 Figma「SpaceDesign · 模板与组件」),可直接 1:1 移植为 SwiftUI 主题,不需要重新"猜"视觉。

若负责人坚持"画布也必须原生",给出独立评估:节点画布 + 网站画布原生重写约 8–12 周,且需放弃现有 React Flow 插件生态。

## 2. 目标与非目标

| 目标 | 非目标 |
|---|---|
| 原生 macOS 应用,单窗口 + 独立设置窗口 | Windows / iPad / Web 版 |
| 完整保留现有业务能力(项目、素材、日历、Alpha、捕获、导出) | 重写 Alpha 服务端或工作流引擎 |
| 界面层级与 SpaceDesign 对齐(侧栏分组、工具栏、面板、浮层) | 复制 SpaceDesign 的商业化(License/付费墙) |
| 二级页面统一为同一套 PageScaffold 与组件 | 复制 SpaceDesign 的 SwiftUI 源码(不可得) |
| 画布类页面可用(暂以 WKWebView 承载) | 本期原生重写 React Flow 画布 |

## 3. 目标架构

```
┌──────────────────────────────────────────────────────────────┐
│ Labs Design.app (SwiftUI)                                    │
│  App / AppModel / MainWindowController / SettingsWindow       │
│  · SidebarView(分组导航) · PageScaffold · 组件库(LabsUI)     │
│  · ContentView: 原生页面 或 WebSurfaceView(WKWebView)         │
└───────────────┬──────────────────────────────────────────────┘
                │ HTTP(127.0.0.1:<port>)+ KVO/通知
┌───────────────▼──────────────────────────────────────────────┐
│ Node 侧车(现有 apps/server,ELECTRON_RUN_AS_NODE → node)     │
│  · /api/state /api/projects /api/assets /api/captures        │
│  · /api/canvas-jobs /api/team/* /api/settings /api/notices    │
│  · alpha 会话代理、SSE 转发、抓取(Chromium)、导出、存储      │
└──────────────────────────────────────────────────────────────┘
```

- **进程**:`Process` 启动侧车;通过 stdout 首行 `{"type":"ready","port":N}` 或 `/api/health` 轮询确认;退出时 `terminate()`;崩溃重启上限 3 次(沿用现有壳策略)。
- **端口**:继续用现有分配逻辑(4600 起);SwiftUI 只读 ready 消息,不写死端口。
- **数据目录**:`~/Library/Application Support/Labs Design`(与现有 Electron 一致,保证迁移无缝)。
- **新目录**:`apps/macos/`(SwiftUI 工程)+ `packages/ui-macos/`(若拆组件库)。

## 4. 页面层级(对齐 SpaceDesign 的证据)

SpaceDesign 的层级(RE 结论):`MainRootView` + `AppSidebar` 四段 + 独立 `SettingsView`(7 tab)/`ConnectAgentsView`/`PaywallView` + 浮层(`InteractiveWebCaptureSheet`、`ForkBrowserSheet`、`StyleZoomSheet`、`AIKeySheet`、`RegionSelectOverlay`)+ 详情面板(`DetailTopBar`、`CaseInsightPanel`、`ForkPanel`、`StyleMixPanel`)。

Labs 的映射(全部 macOS,仅设计师):

| SpaceDesign | Labs Design | 形态 |
|---|---|---|
| 主窗口 + 左侧栏 | 主窗口 + 左侧栏(分组:工作 / 设计 / 资产) | 原生 |
| Featured 精选 | Inspirations 灵感 | 原生 |
| MyStyles 风格 | Styles 风格库 | 原生 |
| Create 创建 | Workbench 专业画布 / 网站画布 | WKWebView |
| Docs 文档 | Documents 文档 | 原生 |
| AgentsWindow | Account / Service(Alpha 账号与连接) | 原生独立窗口 |
| SettingsView(7 tab) | Settings(通用 / 模型 / 账号 / 团队 / 浏览器 / 诊断) | 原生独立窗口 |
| CaptureSheet | New Project 浮层、Capture 浮层 | 原生 sheet |
| Paywall | 不实现 | — |

侧栏结构(沿用 SpaceDesign 的"分组 + 行"视觉,行高 30、图标 15、分组标签 11pt):

```
工作
  工作日历
  我的项目
  任务记录
设计
  专业画布
  应用库
  网站画布
资产
  素材
  风格
  灵感
  文档
```

底部:账号行(头像 + 名称 + 团队切换)。

## 5. 二级页面统一规范(本次重点)

所有二级页面(非画布)必须使用同一个 `PageScaffold`,保证"标题—动作—内容—空态—状态"一致:

```swift
struct PageScaffold<Content: View>: View {
  var title: String            // 17pt / semibold
  var subtitle: String?        // 12pt / secondary
  var actions: [ToolbarAction] // 右侧按钮(次要 → 主要)
  var narrow: Bool = false     // 764pt 内容宽(创建/设置类)
  @ViewBuilder var content: Content
}
```

- 结构:工具栏(高 58,底部 1px 分隔)+ 内容区(左右 26)+ 底部安全留白 56。
- 空态:`EmptyState(title:detail:action:)`,图标 24、标题 14、说明 12、动作按钮。
- 状态:加载用骨架行,错误用 `InlineError`,成功用 toast(3 s)。
- 表单:标签 13 / 控件 36 高 / 圆角 6;分组用 `Panel`(白底、1px `#e7e4de`、圆角 8、内边距 20)。
- 列表行:高 44,选中 `#e9e6e1`,悬停 `#f5f3ef`;行内操作只在悬停/聚焦出现。
- 表格:表头 12 次要色,行 44,数值右对齐,单位 12。
- 浮层:`sheet` 固定尺寸(创建 764×640,捕获 536×620,详情 720×560),`Esc` 关闭,焦点回到触发点。
- 所有页面共用同一 `Toolbar` 组件与同一 `Badge`(24 高)、`Chip`(28 高)、`Segmented`(32 高)。

组件映射(SpaceDesign 符号 → LabsUI):

| SpaceDesign 组件(RE 证据) | LabsUI 组件 |
|---|---|
| `StudioButton` / `StudioPillButton` | `LabsButton`(primary/secondary/quiet/icon 36 高) |
| `StudioChipBar` / `GraySegmented` | `LabsChipBar` / `LabsSegmented` |
| `StudioSection` / `StudioDivider` | `LabsSection` / `LabsDivider` |
| `LintBadge` / `TrialHint` | `LabsBadge` / `LabsHint`(不实现付费提示) |
| `DetailTopBar` | `PageScaffold` 工具栏 |
| `DeviceFramedPreview` | `LabsDevicePreview`(iPhone/Mac 框) |
| `AgentRow` / `AgentIcon` | `AccountRow` / `AccountAvatar` |
| `ImagePreviewSheet` 类浮层 | `LabsPreviewSheet` |
| `RegionSelectOverlay` | `LabsCropOverlay`(捕获/素材裁切) |

## 6. 设计令牌(CSS → SwiftUI)

来自 `theme.css` / `system.css`(Figma 母版 27:906 / 27:840 / 22:785):

| Token | 值 | SwiftUI |
|---|---|---|
| ink | `#1f1e1c` | `.labsInk` |
| muted | `#716e68` | `.labsMuted` |
| quiet | `#9f9c95` | `.labsQuiet` |
| paper | `#ffffff` | `.labsPaper` |
| sidebar | `#f9f8f6` | `.labsSidebar` |
| wash / raised | `#f0efeb` | `.labsRaised` |
| border / hairline | `#e7e4de` | `.labsHairline` |
| subtle | `#f5f3ef` | `.labsSubtle` |
| active | `#e9e6e1` | `.labsActive` |
| link / focus | `#1861ff` | `.labsLink` |
| radius | 4 / 6 / 8 / 12 | `.labsRadiusXS/S/M/L` |
| 字体 | Noto Sans SC / PingFang SC | `.labsBody`(13), `.labsTitle`(17/semibold), `.labsPageTitle`(24/bold) |
| 工具栏 | 58 高,左右 26 | `LabsToolbar` |
| 控件高 | 按钮 36 / chip 28 / segmented 32 / 按钮行 44 | 统一常量 |

在 SwiftUI 中实现为 `enum LabsTokens` + `ViewModifier` 扩展;禁止页面里出现硬编码色值/字号(评审项)。

## 7. 与现有系统的集成

| 集成点 | 方式 |
|---|---|
| 服务启动 | `Process` + `LABS_DATA_ROOT`;读 ready;健康检查 |
| 业务数据 | 直接调 `/api/*`(复用现有契约);Swift `APIClient` + `Codable` 模型 |
| 事件推送 | 现有轮询/SSE 改为 `URLSession.bytes` 流;断线重连与退避 |
| 画布类页面 | `WKWebView` 加载 `http://127.0.0.1:<port>/#canvas`、`#apps`、`#website`;同源 |
| 原生↔Web | `WKScriptMessageHandler` + URL 查询参数(`?project=…`);Web 侧加轻量 `window.labs` 桥 |
| 账号会话 | 现有 Electron `safeStorage` → 迁移为 Keychain(`kSecClassGenericPassword`,service `io.insea.labs-design.alpha`) |
| 文件选择/打开 | `NSOpenPanel` / `NSWorkspace.open` |
| 通知 | `UNUserNotificationCenter`(仅本机任务完成) |
| 剪贴板 | `NSPasteboard`(素材粘贴) |
| 打包 | `xcodebuild` + 拷贝侧车 + 嵌套签名 + 公证;不做自动更新 |

## 8. 分阶段计划

| 阶段 | 交付 | 验收 |
|---|---|---|
| S0 外壳(3d) | SwiftUI 工程、侧栏、工具栏、窗口、设置窗口骨架;侧车启动与健康检查 | 冷启动 < 3 s;设置窗口可开;侧车退出能重启 |
| S1 二级页面(5d) | PageScaffold + LabsUI 组件;项目/新建/文档/素材/风格/灵感 页(原生,读现有 API) | 6 个页面与网页版功能对齐;空态/错误/加载一致 |
| S2 画布承载(4d) | WKWebView 承载 专业画布/应用库/网站画布;原生↔Web 上下文传递 | 打开项目、编辑、保存、返回原生页均正常 |
| S3 账号与协作(4d) | 账号/服务 窗口、日历、任务、设置 6 tab;Keychain 会话 | Alpha 登录跳转/取消/过期三态;日历周月切换 |
| S4 打包与验收(3d) | 签名/公证、迁移脚本、快照测试 | 双击启动、首次授权、升级数据目录无感 |

## 9. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| WKWebView 与 Chromium 渲染差异 | 网站画布/捕获预览像素差异 | 画布预览仍用 Chromium(侧车);WKWebView 只做承载与轻交互 |
| 侧车与签名/公证 | 分发失败 | 嵌套签名顺序:侧车 → app;公证前跑 `codesign --verify --deep` |
| 会话迁移 | 用户需重新登录 | 首次启动迁移:Electron safeStorage 不可读时提示重登(一次性) |
| 纯 Swift 诉求 | 画布体验不一致 | 明确边界:画布 = Web 子系统(本轮);若要原生另立项 |
| 视觉还原缺像素基准 | 细节偏差 | 令牌来自 Figma 母版;建议做一次 SpaceDesign 实机截图对照(见待决策 3) |
| React 页面状态与原生状态双源 | 数据不同步 | 统一以服务端为准;Web 承载页通过 bridge 通知原生刷新 |

## 10. 待决策(需要负责人确认)

1. **架构**:接受"原生外壳 + Node 侧车 + WKWebView 承载画布"吗?(推荐)还是要求纯 Swift,画布也原生重写(工期 +8–12 周)?
2. **侧车体积**:现有 `.app` 已包含 Node 运行时 + Playwright + Chromium;迁移后体积约 300–400 MB,可接受吗?
3. **视觉基准**:是否允许我启动一次 `/Applications/SpaceDesign.app`,用系统截图捕获关键界面(侧栏/设置/捕获浮层)作为像素对照?只读操作,不改目标。
4. **画布终局**:专业画布长期保留 Web,还是 P2 之后原生化?这决定 S2 的接口设计(是否需要更厚的 bridge)。
