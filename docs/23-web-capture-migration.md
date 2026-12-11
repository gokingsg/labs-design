# 23 · 网页抓取原生迁移计划（多 agent 并行）

> 2026-12-11 起草。负责人决定：网站画布（docs/22）暂缓，先做网页抓取；首期产出为**项目素材 + Figma 可编辑图层**（不做 SpaceDesign 式「复刻给 Agent」）；由 pi 派多个 agent 并行实现，集成负责人只做契约、派发、审查与合入。
> 取代 docs/15 中 X15（WebCapture）与 X18（Figma 插件桥）的粗粒度任务卡。

## 0. 目标与边界

| 范围 | 内容 |
|---|---|
| 抓取 | 输入网址一键抓取（离屏、匿名）；或在内置浏览器里边逛边抓当前页（复用浏览器登录态，可连抓多页）。尺寸：桌面 1440 / 移动 375 / 两者；可关闭网页脚本做静态抓取 |
| 稳定 | 冻结计时器与动画、展开页面外层滚动区、整页滚动触发懒加载与滚动揭示、固定背景改为随页面滚动、截图与结构取自同一帧 |
| 产物 | 整页截图与首屏缩略图；`figma-import.json`（`labs-figma-capture/1`，与网页版同构）：文字、图片、SVG、渐变、阴影、模糊、旋转、flex 布局意图、表单、canvas/iframe/video 区域截图；素材按 SHA-256 归档；缺失字体与降级警告 |
| 降级 | 某个宽度失败时保留成功的宽度并标记 `partial`（首期 `partial` 只表示有宽度失败）；截图到高度上限、素材无法下载只给警告，不改变状态；全部失败时报具体原因，不留半成品 |
| 存储 | 抓取存入项目文件夹 `抓取/`，或不归属项目时存入应用数据目录；历史列表、详情、移入废纸篓 |
| 素材 | 截图或页面图片「存入项目素材」（`AssetOrigin.capture(url:)`，进 `素材/参考`） |
| Figma | ① 导出图层包 ZIP（离线插件从文件导入，网页版已有路径）；② 发送到 Figma：插件连接本机桥接端口自动取图层（web-to-figma 的路径） |

**不做**：复刻成设计交给 Agent；截图或 HTML 文件作为输入；多路由自动发现（web-to-figma 的 BFS）；带 Chromium；在应用内运行 Node。WKWebView 只加载用户请求的网页与本地文件。

**回归基准**：抓取规则以 `packages/capture/`（网页版，含 SVG 清理加固）与 `~/Codex/web-to-figma/src/snapshot/`（只读）为准；Figma 重建以 `apps/renderer/public/figma-importer/` 与 web-to-figma `figma-plugin/` 为准。

## 1. 现状盘点

| 源（只读） | 规模 | 职责 | 迁到 |
|---|---|---|---|
| `packages/capture/upstream/dom-serializer.cjs` | 801 行 | 页面内序列化（自包含函数，可直接注入） | CP2（原样作为资源） |
| `packages/capture/upstream/capture-state.cjs` | 132 行 | 计时器冻结、动画冻结（含 CDP）、展开滚动区、区域隔离截图 | CP1 / CP2 |
| `packages/capture/capture.mjs` | 120 行 | 整体流程、视口、滚动、截图上限、汇总 `figma-import.json` | CP1 |
| `packages/capture/archive.mjs` | 111 行 | 素材归档（类型识别、转 PNG、SHA-256、上限、区域截图） | CP2 |
| `packages/capture/public-network.mjs` | 71 行 | 公开网络校验（保留网段、DNS 结果检查、总量上限） | CP0（网址规则）/ CP2（下载） |
| web-to-figma `screenshotter.js`、`web-navigation.js`、`background-capture.js` | 约 920 行 | 分段截图、导航重试、备用节点、背景图截取 | CP1 参考 |
| `packages/capture/figma-bundle.mjs` | 37 行 | 图层包 ZIP | CP4 |
| `apps/renderer/public/figma-importer/` | 1,136 行 | Labs 离线导入插件（读 `labs-figma-capture/1`） | CP4 |
| web-to-figma `figma-plugin/`、`src/web-import/server.js` | 1,121 + 218 行 | 实时投递插件与本机 HTTP 协议 | CP4（插件合并）/ CP5（桥接） |
| `apps/renderer/src/CaptureWorkspace.tsx` | — | 网页版抓取页（尺寸、脚本开关、记录、图层包、存素材） | CP6 参考 |

**WKWebView 替换要点**：无 CDP——动画冻结改为 `document.getAnimations()` 逐个暂停；无法拦截 http(s) 子资源——素材在页面内 `fetch` 优先、`URLSession` 兜底（经 DNS 公开网络检查）；无 `prefers-reduced-motion` 模拟——用注入样式关闭过渡与动画；整页截图按内容高度分段 `takeSnapshot` 后在 Core Graphics 中拼接；移动端用 iPhone UA + 375 宽。

## 2. 决策

| 编号 | 决策 | 结论 |
|---|---|---|
| C0 | 首期产出 | **素材 + Figma 图层**（负责人 2026-12-11 确认） |
| C1 | 抓取方式 | 一键抓取（离屏）+ 内置浏览器抓当前页，两种都做（采纳建议，负责人可改） |
| C2 | 引擎 | WKWebView，序列化脚本原样注入；不带 Chromium（AGENTS.md 规则） |
| C3 | 入口 | 侧栏「设计」下新增「网页抓取」（采纳建议） |
| C4 | 存储 | 项目文件夹 `抓取/<时间>-<域名>/`，索引 `.labs/captures.json`；不归属项目时 `<数据目录>/captures/`（docs/04 §14，**待负责人审**） |
| C5 | Figma 交付 | 图层包 ZIP 与实时投递都做；合并为一个 Labs 插件（从文件导入 / 连接 Labs Design 两种方式），插件 id 保持 `labs-design-web-layer-importer`，与独立版 web-to-figma 插件区分（`appId: "labs-design"`），端口与它同段 9537–9546 顺延共存 |
| C6 | 网页版旧抓取 | 首期不迁入（网页版抓取未进项目，量少）；如需要另开卡 |

## 3. 目标结构与契约（CP0 已落地）

```
apps/macos/Sources/LabsWebCapture/      Foundation + WebKit + Network + ImageIO；不依赖界面与其它 Labs 模块
  Contracts.swift                       CP0（集成负责人维护，其他卡不得修改）
  Engine/                               CP1  离屏/浏览器抓取、稳定、整页截图、汇总输出
  Serialize/  Archive/                  CP2  注入序列化、素材归档、区域截图
  Store/                                CP3  抓取目录与索引
  Figma/                                CP4  ZIP 写入器、图层包
  Bridge/                               CP5  本机 HTTP 桥接
  Resources/  scripts/  figma-importer/ SOURCE.md
apps/macos/Sources/LabsDesign/Capture/  CP6  抓取页面、内置浏览器、详情、存素材、Figma 操作
figma-plugin/                           CP4  合并后的 Labs 插件源码（同步一份到 Resources/figma-importer/）
apps/macos/Tests/LabsWebCaptureTests/   各卡测试（文件名以卡号开头）
tests/fixtures/capture/                 CP2 本地测试页面与网页版对照样例
```

契约见 `apps/macos/Sources/LabsWebCapture/Contracts.swift`：`CaptureRequest`、`CaptureURLPolicy`（已实现并测试）、`CaptureStage`、`PageSerializer`（CP2 实现）、`WebCaptureEngine`（CP1 实现）、`CaptureOutput` / `CaptureManifest`、`CaptureStore`（CP3 实现）、`FigmaBundleWriting`（CP4）、`FigmaBridge`（CP5）。

**字体**：抓取只记录网页使用的字体（`CaptureViewSummary.fonts`），无法判断本机或 Figma 是否缺失；缺失字体由 Figma 插件导入时检查并替换（2026-12-11，CP6 提出，负责人采纳）。界面显示「网页使用的字体」并注明「缺失字体由 Figma 插件在导入时检查」。

**抓取目录内容**（docs/04 §14）：`capture.json`（`CaptureManifest`）、`figma-import.json`、`pc.png` / `mobile.png`（整页，高度上限 16384 px，超出截断并警告）、`pc-thumb.png` / `mobile-thumb.png`。

### 3.1 插件与桥接协议 `labs-figma-bridge/1`（CP4 插件与 CP5 桥接共同遵守）

只监听 `127.0.0.1`，端口 9537 起顺延到 9546。所有响应带 `Access-Control-Allow-Origin: *`、`Cache-Control: no-store`，`OPTIONS` 回 204，预检另加 `Access-Control-Allow-Private-Network: true`（Figma 桌面端为 Chromium 内核）；只接受 `Host` 为 `127.0.0.1:<端口>` 或 `localhost:<端口>` 的请求（防 DNS 重绑定），否则 403。插件在 UI iframe 里依次探测各端口，`server-info` 的 `appId` 为 `labs-design` 才算连上（独立版 web-to-figma 的 `appId` 是 `web-to-figma`，跳过）。

| 方法与路径 | 请求 | 响应 |
|---|---|---|
| `GET /api/server-info` | — | `{"appId":"labs-design","name":"Labs Design","protocol":"labs-figma-bridge/1","serverId":"<随机>"}` |
| `GET /api/pending?plugin=<插件版本>` | — | `{"pending":null}` 或 `{"pending":{"id":"<排队id>","title":"...","requestId":"<随机>","serverId":"..."}}`；插件约每 1.5 秒轮询，桥接据此更新「已连接」状态（8 秒无轮询视为断开） |
| `GET /api/captures/<id>?requestId=<rid>` | — | 该抓取的 `figma-import.json` 原样字节（`application/json`）；id 或 requestId 不符回 409 `{"error":"该导入任务已失效"}` |
| `POST /api/sync-start` | `{"id","requestId","serverId"}` | `{"ok":true}`；不符回 `{"ok":false}` |
| `POST /api/sync-done` | `{"id","requestId","serverId","success":bool,"imports":[{"size":"pc","frameId":"...","nodeCount":n}],"error"?:string}` | `{"ok":true}`；成功判定：`success` 为真且每个请求的宽度都有 `nodeCount > 0` 的记录 |

插件拿到 `figma-import.json` 后走与「从文件导入」完全相同的重建代码。请求体上限 1 MB；其它路径回 404 `{"error":"没有此功能"}`。同一时刻只排一个任务，新排队覆盖未开始的旧任务。

## 4. 任务卡

通用要求：遵守 AGENTS.md（中文文案、无 emoji、只用 LabsTokens/LabsUI、二级页面走 `PageScaffold`、不加依赖、不碰源项目与 SpaceDesign）；只写本卡 `write:` 范围；不得修改 `Contracts.swift` 与 `Package.swift`；交付写 `docs/evidence/<卡号>/验收.md`。派发提示词在 `docs/dispatch/CP*.md`。

| 卡 | 内容 | write | 依赖 |
|---|---|---|---|
| CP1 抓取引擎 | `WebCaptureEngine` 实现：离屏 WKWebView（每宽度一个）、移动 UA、导航与一次重试、HTML 类型检查、DNS 公开网络检查、稳定流程、整页分段截图拼接与上限、缩略图、调用 `PageSerializer`、汇总 `figma-import.json` 与清单、部分失败与取消 | `Engine/**`、`Resources/scripts/capture-state.js`、`Tests/LabsWebCaptureTests/CP1*` | CP0 |
| CP2 序列化与素材 | `PageSerializer` 实现：注入 `dom-serializer.js`、标题与小标题、素材归档（页面内 fetch → URLSession 兜底、类型识别、ImageIO 转 PNG ≤2500 px、SHA-256 去重、单图 6 MB / 单宽度 18 MB 上限、警告文案同网页版）、区域隔离截图（≤24 个）；本地测试页与网页版对照 | `Serialize/**`、`Archive/**`、`Resources/scripts/dom-serializer.js`、`tests/fixtures/capture/**`、`Tests/LabsWebCaptureTests/CP2*` | CP0 |
| CP3 存储 | `CaptureStore` 实现：目录命名与去重、原子写入、索引读写与重建、两种位置、移入废纸篓、只读项目拒写 | `Store/**`、`Tests/LabsWebCaptureTests/CP3*` | CP0 |
| CP4 图层包与插件 | 自写 ZIP 写入器（Compression 框架 deflate + CRC32）、`FigmaBundleWriting` 实现（条目同网页版）；合并插件：离线导入 + 连接 Labs Design 自动接收（协议 §3.1）；插件同步进资源 | `Figma/**`、`figma-plugin/**`、`Resources/figma-importer/**`、`Tests/LabsWebCaptureTests/CP4*` | CP0 |
| CP5 实时投递桥接 | `FigmaBridge` 实现：Network.framework 只监听 127.0.0.1，9537–9546 顺延；协议 `labs-figma-bridge/1`（§3.1）；改 docs/03 §3 端口说明 | `Bridge/**`、`Tests/LabsWebCaptureTests/CP5*`、docs/03 §3 一行 | CP4（第 2 批） |
| CP6 抓取页面 | 侧栏入口与路由；网址输入、尺寸、脚本开关、一键抓取；内置浏览器（地址栏、前进后退、刷新、抓取当前页）；进度与取消；历史列表；详情（双宽截图、统计、字体与警告、partial 标记）；存入项目素材；导出图层包；发送到 Figma（桥接状态）。依赖只经协议，测试用假实现 | `LabsDesign/Capture/**`、`Shell.swift` 与 `Store.swift`/`App.swift` 中路由几行、`Tests/LabsDesignTests/CP6*` | CP0 |
| CP7 集成与验收 | 集成负责人：接线、3 个公开站点成功、1 个强反爬站点降级、Figma 两条路径实测、证据与 STATUS | — | 全部 |
| CP8 导入保真度对齐 | 负责人 Figma 实测 example.com 字形被压窄、行宽与换行不符（2026-12-11）。用源项目 web-to-figma 的抓取（Chromium）与 Labs（WKWebView）对拍同一批网址的图层数据，逐项对照源项目抓取端处理并移植；插件字体选择不再挑宽度变体、系统字体按候选链回退；图片格式保证 Figma 可接受 | 插件 `code.js` 三份、`Engine/`、`Serialize/`、`Archive/`、`Figma/`、`Resources/scripts/`、`Tests/LabsWebCaptureTests/CP8*`、`apps/macos/scripts/cp8-compare/` | CP7 |

## 5. 并行编排

```
CP0（已完成，集成负责人）
第 1 批（并行）  CP1 · CP2 · CP3 · CP4 · CP6
第 2 批          CP5（需 CP4 插件协议）
第 3 批          CP7（集成负责人）
第 4 批          CP8（负责人 Figma 实测后追加）
```

## 6. 风险

| 风险 | 应对 |
|---|---|
| WKWebView 对强反爬与需登录站点失败 | 内置浏览器模式复用登录态；失败时如实报原因与降级 |
| 离屏 WKWebView 不绘制或节流 | 视图挂在屏外窗口并 `orderFrontRegardless`（同 PC05b WebRender 做法） |
| 长页截图拼接接缝、固定头部重复 | 分段截取前隐藏 `position: fixed/sticky` 的非首段重复；或调高视图到内容高度后单次截取，CP1 实测择优 |
| 防盗链导致素材缺失 | 页面内 fetch 带页面来源；失败计数写入警告 |
| 端口与独立版 web-to-figma 冲突 | 同段顺延；插件按 `appId` 识别 |
