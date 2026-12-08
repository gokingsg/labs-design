# 14 · 纯 Swift 实施方案(取代 12 的混合建议)

> 2026-12-02 负责人决定:**纯 Swift 架构**,不再保留 Electron/Node 侧车。
> 本文给出边界定义、JS 资产盘点、三块重资产的详设、工期、风险与取舍、任务卡 X01–X16。
> 前置阅读:`12-swiftui-rewrite.md`(层级/令牌/组件映射仍然有效,仅"混合架构"部分作废)、`01-reverse-engineering-space-design.md`。

## 1. "纯 Swift"的边界(必须先定义清楚)

| 属于纯 Swift | 不属于纯 Swift(但允许存在) |
|---|---|
| 全部窗口、侧栏、页面、浮层、设置、日历、任务 | Figma 插件脚本(运行在 Figma 内,不是本应用代码) |
| 项目/素材/捕获/团队/设置的全部本地逻辑与存储 | Alpha 服务端与其工作流(远端服务) |
| 节点画布、网站画布、编排与执行 | 生成的设计 HTML 本身(由用户/Agent/Alpha 产出) |
| Alpha 登录、SSE、任务与运行记录 | — |
| 打包、签名、公证、更新策略 | — |

**WKWebView 只保留一个角色:HTML 渲染器**(预览生成的设计、抓取网页、双宽网站预览)。它不承载任何应用界面——这与 SpaceDesign 的架构一致(原生外壳 + WebKit 渲染内容),也是"纯 Swift"与"Electron 套壳"的本质区别。

## 2. 现有 JS/Node 资产盘点与 Swift 化路径

| 现有资产 | 职责 | Swift 方案 | 工作量 | 风险 |
|---|---|---|---|---|
| `apps/server/src/server.mjs`(13 个路由) | 状态、项目、素材、捕获、团队、设置、通知、风格收藏 | Swift `LocalService`(HTTP 或直接进程内调用,见 §3) | 2–3 周 | 低 |
| `server/src/store.mjs` | JSON 文件存储、版本、锁 | `ProjectStore`(FileManager + 原子写 + 锁) | 1 周 | 低 |
| `server/src/alpha/*` | 登录、会话、SSE 转发、错误映射 | `AlphaClient`(ASWebAuthenticationSession + URLSession bytes) | 2 周 | 中:SSE 断线恢复需重放 runlog |
| `node-canvas/server/*`(25+ 文件) | 节点执行、Studio 运行、PPT、融合、分离、创意 | `WorkflowRunner` 调 Alpha;本地工具节点逐个重估 | 3–4 周(不含本地图像处理) | 高:resvg/three/PPT 组合依赖重 |
| `node-canvas/src/flow/*`(React Flow) | 节点画布交互 | `GraphCanvas`(AppKit NSView 自绘,见 §4) | 6–8 周 | 高:交互密度最高 |
| `renderer/src/*`(React) | 20 个页面 | SwiftUI 页面(见 12 §4/§5) | 4–5 周 | 低 |
| `packages/capture/*`(Playwright) | 网页抓取、资产、图层包 | `WebCapture`(WKWebView + JS 注入 + 截图拼接) | 2 周 | 中:反爬/SPA/跨域限制 |
| `packages/render/*`(Chromium) | 双宽渲染、导出 ZIP | `WebsiteRenderer`(WKWebView 双宽快照 + ZIP) | 2 周 | 中:渲染差异需校准 |
| `packages/ui-macos`(计划) | 设计令牌与组件 | `LabsUI` | 2 周 | 低 |
| three.js 3D 画廊 | 签名模块展示 | SceneKit/RealityKit 重写,或先静态 | 1–2 周(或后置) | 中 |

## 3. 目标架构(无 Node)

```
┌───────────────────────────────────────────────────────────────┐
│ Labs Design.app(SwiftUI + AppKit)                             │
│  App / AppModel / MainWindow / SettingsWindow                 │
│  ├─ LabsUI(令牌、PageScaffold、组件)                          │
│  ├─ Pages(项目/文档/素材/风格/灵感/任务/日历/账号/设置)       │
│  ├─ GraphCanvas(AppKit 自绘节点画布)                          │
│  ├─ WebsiteCanvas + WebsiteRenderer(WKWebView 预览 + 导出)    │
│  ├─ WebCapture(WKWebView 抓取)                                │
│  ├─ AlphaClient(登录/SSE/runlog/版本)                         │
│  ├─ ProjectStore(JSON 目录,兼容现有格式)                      │
│  ├─ TeamHub(Network.framework 本地 HTTP,队员加入)             │
│  └─ PluginBridge(本地 HTTP,给 Figma 插件投递图层包)          │
└───────────────┬───────────────────────────────────────────────┘
                │ HTTPS + SSE
        Alpha Intelligence(能力工作流)
```

- 不再有 127.0.0.1 页面服务;预览/抓取用的 WKWebView 直接加载 `file://`(本地 HTML)或远端 URL。
- 仍保留两个**本地监听**端口(仅本机):Figma 插件投递(9537–9546,登记见表)、团队中枢(4620)。前者是外部进程与本应用通信的必要接口,不是应用 UI。
- 单实例锁、菜单、快捷键、`NSOpenPanel`、Keychain、`UNUserNotificationCenter` 全部原生。

## 4. 三块重资产详设

### 4.1 原生节点画布(GraphCanvas)

选型:**AppKit `NSView` + Core Graphics 自绘**(不用 SwiftUI `Canvas`,因为需要精确命中测试、手势与性能)。

| 能力 | 实现 |
|---|---|
| 视口 | 自定义 transform(平移/缩放 10%–400%),`scrollWheel` + `magnify` 手势;缩放锚点=鼠标位置 |
| 节点 | `GraphNode` 值类型 + `NodeView` 绘制(标题、图标、端口、状态角标 24);选中/悬停/禁用三态 |
| 连线 | 三次贝塞尔;命中测试用采样点到曲线距离;拖拽连线时高亮可连端口 |
| 编辑 | 框选、多选、对齐辅助线、吸附(8px)、复制粘贴、删除、撤销/重做(命令栈,100 步) |
| 端口 | 类型化(文本/图像/文件/风格/任意),同类型才可连;单输入端口只接一条线(P0 规则) |
| 画布辅助 | 小地图、适应窗口、缩放控件、网格背景、空态引导 |
| 节点库 | 左侧面板按能力分组;搜索;拖入画布 |
| 属性面板 | 选中节点右侧表单(字段由能力 schema 动态生成) |
| 执行 | `WorkflowRunner` 按拓扑序调用 `AlphaClient`;单节点试跑、跳过(bypass)、日志与进度 SSE |
| 版本 | 画布 JSON 存项目目录,带版本与快照;发布 = 编译成应用清单(沿用 T23 的 AppManifest 规则) |

**为什么可行**:现有 node-canvas 的交互复杂度主要在"React Flow 的通用能力";我们的业务只需要节点/连线/分组/缩放/撤销,AppKit 自绘是完全成熟的路径(参考 Sketch/Figma 类工具的实现方式)。代价是**没有现成组件**,所有交互要自己写、自己测。

### 4.2 原生抓取(WebCapture)

| 能力 | WKWebView 方案 | 与 Playwright 的差距 |
|---|---|---|
| 页面加载 | `WKWebView` 离屏加载,等待 `didFinish` + 网络静默(500ms) | 无头 Chromium 更稳 |
| 结构提取 | `evaluateJavaScript` 注入序列化脚本,产出 DOM 树 + 计算样式子集 | 基本等价 |
| 整页截图 | 按视口滚动拼接(`takeSnapshot` × N),或 `createPDF` 转图 | 长页拼接有接缝风险 |
| 资源落盘 | `WKURLSchemeHandler` 拦截子资源,或 JS 收集 URL 后 `URLSession` 下载 | 跨域/防盗链会失败,需降级 |
| 登录态/反爬 | 无 cookie 复用;受 WKWebView UA 与指纹限制 | 明显弱于 Chromium |
| 降级 | 失败时保存"仅截图 + 可见文本",标记 `partial` | 可接受 |

**结论**:抓取能力从"工程级"降到"可用级"。对公开静态页、营销页足够;对强反爬站点会失败,UI 必须显式标注降级。

### 4.3 原生网站画布 + 渲染导出(WebsiteCanvas / WebsiteRenderer)

- 模块库(34)与排序:dnd 用原生拖拽(NSItemProvider / SwiftUI.onDrag),保留现有模块数据格式。
- 双宽预览:WKWebView 加载本地生成的 HTML,宽度 1440/375;快照用 `takeSnapshot`。
- 导出:ZIP 用 `Archive`(Apple Archive)或自写 ZIP;预渲染 HTML 与资源相对路径,保持现有包结构。
- 版本/恢复:沿用现有目录格式与哈希校验。

## 5. 数据兼容与迁移(关键)

- **直接读写现有数据目录**:`~/Library/Application Support/Labs Design`(网页版为 `Labs Design Browser`)。Swift 端按现有 JSON 结构与文件名读写,保证旧项目、素材、捕获、日历、风格全部可见。
- 存储层用 `Codable` 定义同构模型;首启做一次"结构校验 + 备份",失败则只读打开并提示。
- 团队中枢:现有 hub 是 Node HTTP;Swift 版需兼容同一协议(`/team/health`、`/team/join`、`/team/events`),以便旧版本与混合期互通。
- Figma 插件协议不变(manifest + 本地端口 9537–9546)。

## 6. 工期与阶段(1 名资深 Swift,按 3 个 agent 并行折算)

| 阶段 | 内容 | 单人 | 并行实现 |
|---|---|---|---|
| A 核心 | 壳、LabsUI、PageScaffold、项目/文档/素材/风格/灵感、存储、设置、账号、日历、任务 | 8 周 | 5–6 周 |
| B 重度 | 原生节点画布、WorkflowRunner、网站画布、渲染导出、抓取 | 10 周 | 6–8 周 |
| C 收尾 | 团队中枢、Figma 桥、3D 画廊、打包公证、测试与视觉回归 | 3 周 | 2 周 |
| 合计 | — | **约 21 周** | **约 12–14 周(3 agents 并行)** |

**关键路径 = 节点画布(B)**。A 与 B 可并行;若画布延期,应用可先以"只读画布 + 网站画布"上线。

## 7. 明确取舍(纯 Swift 要放弃什么)

| 放弃 | 影响 | 补偿 |
|---|---|---|
| React Flow 生态 | 自动布局、小地图、插件化节点需自建 | 自绘实现核心交互,后续再做自动布局 |
| Chromium 抓取 | 反爬站点失败、SPA 支持弱 | 显式降级;必要时后续做"外部浏览器扩展"方案 |
| three.js | 3D 画廊需 SceneKit 重写 | 先静态封面,后置 3D |
| 本地 PPT/融合/分离等 JS 图像处理 | 需逐个重估 | 优先保留"调 Alpha 工作流"的路径,本地合成后置 |
| 网页版评审入口 | 失去浏览器直接评审 | 用 SwiftUI Preview + 快照测试替代;设计稿仍在 Figma |

## 8. 每阶段验收

| 阶段 | 验收 |
|---|---|
| A | 冷启动 < 2 s;20 个页面可导航;旧数据完整可见;日历周月、账号登录三态、设置 6 tab 可用;`xcodebuild test` 通过 |
| B | 画布可新建/连线/撤销/缩放;单节点试跑与整图运行走真实 Alpha;网站画布 1440/375 快照;导出 ZIP 离线可开;抓取成功/降级两态可复现 |
| C | 双击启动;公证通过;Figma 插件投递成功;3D 画廊可用或明确标注未启;UI 快照差异在阈值内 |

## 9. 待确认(影响 B 的范围)

1. **节点画布原生**(6–8 周)是否接受?若要求 3 个月内出可用版,建议画布先只做"只读展示 + 运行",编辑能力后置。
2. **抓取降级**是否接受?若必须保留强反爬站点能力,需要另立"外部浏览器扩展/远程抓取服务"方案。
3. **3D 画廊**:SceneKit 重写(1–2 周)还是先静态?
4. **本地图像处理节点**(融合/分离/PPT)是否保留?保留则需逐项移植,预计 +3 周。
