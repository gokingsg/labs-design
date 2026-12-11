你是 Labs Design 项目的开发 agent，任务是 **CP6 · 网页抓取页面**。当前目录是你专用的 git worktree，已经在分支 `cp6-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）要接入网页抓取：抓取网页得到整页截图、可编辑图层结构（`figma-import.json`，格式 `labs-figma-capture/1`，与网页版同构）与素材，存进项目，再存入素材或导入 Figma。规划见 `docs/23-web-capture-migration.md`。集成负责人已完成契约 CP0：新 target `LabsWebCapture`（`apps/macos/Sources/LabsWebCapture/Contracts.swift`，Foundation + WebKit + Network + ImageIO 等系统框架，不依赖界面与其它 Labs 模块）。同一批里 CP1（抓取引擎）、CP2（序列化与素材）、CP3（存储）、CP4（图层包与插件）、CP6（抓取页面）在别的 worktree 并行开发，彼此只经契约里的协议衔接。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）
3. `docs/04-data-model.md` §14（抓取存储）与 §11（项目文件夹与素材）
4. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）与 `apps/macos/Tests/LabsWebCaptureTests/CP0ContractTests.swift`
5. `docs/16-space-design-ui-motion.md`、`docs/17-spacedesign-pixel-baseline.md`（界面风格与令牌约定）；`apps/macos/Sources/LabsDesign/DesignSystem.swift`（`Labs`、`LabsMotion` 令牌与 `LabsButton`、`LabsPanel`、`LabsToolbar`、`LabsSegmented`、`LabsBadge`、`LabsEmpty`、`LabsHint`、`LabsTextField` 等组件）、`Shell.swift`（`PageScaffold`、侧栏）
6. 现有页面写法参考（只读）：`apps/macos/Sources/LabsDesign/Apps/AppsLibraryPage.swift`、`Assets/` 下的素材页与 `SaveToLibraryButton.swift`、`Projects/ProjectLibrary.swift`（当前项目、`save(_:to:)`、`folder(_:)`）
7. 网页版抓取页（只读，功能参考）：`apps/renderer/src/CaptureWorkspace.tsx`；SpaceDesign「复刻页面」的网址输入 + 「打开网页」形式（见 docs/23 §0，首期不做截图/HTML 输入与「交给 Agent」）

## 要做的事

页面与组件放 `apps/macos/Sources/LabsDesign/Capture/`。**只依赖契约里的协议**：用一个 `CaptureServices`（或同类）结构体注入 `WebCaptureEngine`、`CaptureStore`、`FigmaBundleWriting`、`FigmaBridge?`（第 2 批才有，可为空）与一个「存入素材」闭包，默认值由集成负责人在 CP7 接上真实实现；你在本卡给出用于预览与测试的假实现（结果显式标「示意数据」，不得冒充真实抓取）。

1. **入口与路由**：侧栏「设计」组在「网站画布」后加「网页抓取」（SF Symbol 自选，与侧栏风格一致）；`Route` 加 `.capture`；`App.swift` 路由名 `capture`（快照参数用）。
2. **页面**（`PageScaffold` + `LabsToolbar`，标题「网页抓取」，副标题「把公开网页抓成可编辑图层与素材」）：
   - 网址输入（占位「粘贴网址，例如 example.com」）、尺寸（`CaptureSizes` 三项）、「执行网页脚本」开关、归属（当前项目 / 不归属项目，读 `ProjectLibrary`）。
   - 两个动作：「打开网页」进入内置浏览器；「直接抓取」一键抓取（`mode: .quick`）。
   - 抓取中：阶段文案（`CaptureStage.text`）、取消按钮；失败显示原因与「重试」。
3. **内置浏览器**（sheet 或页面内面板，WKWebView 用 `NSViewRepresentable` 包装）：地址栏、后退/前进/刷新、加载进度；只允许 http(s) 且经 `CaptureURLPolicy` 的导航，其它导航（`file:`、自定义 scheme、下载、新窗口）拦截并提示；「抓取当前页」用当前网址与浏览器的 `WKWebsiteDataStore` 调引擎（`mode: .interactive`），抓完留在浏览器可继续逛下一页，已抓的页面在面板里列出。浏览器数据存储用一个持久的独立存储（不与应用其它 WKWebView 混用），设置里给「清除浏览器数据」入口放在页面菜单即可。
4. **历史列表**：当前归属位置的抓取（`CaptureStore.list`），每行缩略图、标题、域名、时间、尺寸标签、`partial` 标记；右键或菜单「在访达中显示」「移到废纸篓」。
5. **详情**：双宽截图切换（长图可滚动，`LabsSegmented` 切桌面/移动）、统计（文字/图片/矢量/容器/截图区域，取 `stats`）、网页使用的字体（取 `fonts`，附说明「缺失字体由 Figma 插件在导入时检查」）、警告与失败（`partial` 时醒目显示原因）、来源网址可在系统浏览器打开（经确认）。
6. **操作**：「存入项目素材」——可多选截图与页面图片（图片取自 `figma-import.json` 的 `assets`），用注入闭包保存（来源 `capture(url:)`）；不归属项目时提示先选项目或存入公共库（照 `SaveToLibraryButton` 的目标规则）。「导出 Figma 图层包」——保存面板选位置后调 `FigmaBundleWriting`。「发送到 Figma」——桥接为空时置灰并说明「实时投递将在下一版提供，可先导出图层包」；有桥接时显示连接状态与排队结果。附「首次使用」说明（安装插件：「插件 → 开发 → 从 manifest 导入插件」）。
7. 空态：没有抓取记录时给出简短引导与一个示例网址按钮（只填入输入框，不自动抓取）。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsDesign/Capture/**`（新建）
- `apps/macos/Sources/LabsDesign/Shell.swift`：只加侧栏一项与 `case .capture` 一行
- `apps/macos/Sources/LabsDesign/Store.swift`：只在 `Route` 加 `capture`
- `apps/macos/Sources/LabsDesign/App.swift`：只在路由名解析加一行
- `apps/macos/Tests/LabsDesignTests/CP6*.swift`
- `docs/evidence/CP6/**`

**不要动** `Shell.swift` 里 `.website` 那一行（主仓库另有未提交的改动），也不要改其它页面。

## 测试与证据

- 视图模型单测：网址校验与错误文案、阶段流转、取消、`partial` 展示、存素材多选、图层包导出调用、桥接为空时置灰。
- 离屏快照（参考 `Tests/LabsDesignTests/PC12ShellSnapshotTests.swift` 的整窗写法，环境变量 `LABS_CP6_EVIDENCE=<目录>` 时写 PNG）：空态、抓取中、详情（桌面）、详情（移动 + partial 警告）、内置浏览器面板（不加载外网，用本地 HTML 或空白页）、存素材选择。放进 `docs/evidence/CP6/`。
- 只用 `Labs.*` 令牌，不硬编码颜色、字号、圆角（评审项）。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP6/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP6 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp6-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
