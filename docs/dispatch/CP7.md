你是 Labs Design 项目的开发 agent，任务是 **CP7 · 网页抓取集成与真实站点验收**。当前目录是你专用的 git worktree，已经在分支 `cp7-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（`apps/macos`）的网页抓取 CP0–CP6 已全部合入 main（见 `docs/23-web-capture-migration.md`）：
- `LabsWebCapture`：`WKWebCaptureEngine`（CP1）、`WKPageSerializer`（CP2）、`FileCaptureStore`（CP3）、`FigmaBundleWriter` / `ZipWriter`（CP4）、`LocalFigmaBridge`（CP5）。
- `LabsDesign/Capture/`：抓取页面与内置浏览器（CP6），通过环境值 `captureServices`（`CaptureModel.swift` 的 `CaptureServices`）注入服务；当前正式入口未注入，页面显示「网页抓取服务尚未接入」。
- 合并版 Figma 插件在 `figma-plugin/`（资源副本 `Resources/figma-importer/`）。

各卡都只用桩或本地页面测过，从未把真实组件串起来跑过真实网站。你的任务是接线、实测、修掉实测暴露的问题。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）、`docs/04-data-model.md` §14
3. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）
4. 各卡交接：`docs/evidence/CP1/验收.md` … `docs/evidence/CP6/验收.md`（尤其 CP5 第 74–77 行、CP6 第 71 行起的接线说明）
5. `apps/macos/Sources/LabsDesign/Capture/` 全部、`Shell.swift`（`RootView`、`SidebarView.groups`）、`App.swift`、`Projects/ProjectLibrary.swift`、`Graph/Integration/CanvasDraftFiles.swift`（`CanvasDataDirectory.live`）

## 要做的事

1. **生产接线**（新文件放 `LabsDesign/Capture/`，如 `CaptureLiveServices.swift`）：组合 `WKWebCaptureEngine(serializer: WKPageSerializer())`（按 CP1/CP2 交接的实际初始化方式）、`FileCaptureStore()`、`FigmaBundleWriter()`、应用级单例 `LocalFigmaBridge()`（首次点「发送到 Figma」时 `start()`，应用退出时 `stop()`）、存素材闭包（转发 `ProjectLibrary.save(_:to:)`，来源 `capture(url:)`）。不归属项目的根目录用 `CanvasDataDirectory.live`（为空时页面提示不可用，不要回落到别处）。在 `RootView` 与 `.environmentObject(library)` 同层用 `.environment(\.captureServices, …)` 注入。内置浏览器用一个独立的持久数据存储（`WKWebsiteDataStore(forIdentifier:)`，固定 UUID 常量），与应用其它 WKWebView 隔离。
2. **发送到 Figma**：接上桥接后按钮可用；界面显示桥接状态（未启动 / 等待插件连接，端口 N / 已连接 / 端口均被占用）与本次投递结果（已被插件取走、导入成功各宽度节点数、失败原因），文案中文。没装插件时给出「插件 → 开发 → 从 manifest 导入插件」指引，并提供「在访达中显示插件文件夹」（指向应用资源里的 `figma-importer/`）。
3. **侧栏**：把 CP6 用条件拼接加的「网页抓取」改为写进 `SidebarView.groups` 的「设计」组（排在「网站画布」后），删掉 `ForEach` 里的拼接。**不要改** `Shell.swift` 里 `case .website` 那几行（主仓库另有未提交改动）。
4. **测试加固**：
   - `CP3CaptureStoreTests` 与 `CP6SnapshotTests` 在临时目录经过软链接（例如 `/tmp` → `/private/tmp`）时失败：前者比对路径前未统一解析软链接，后者触发项目存储的 `outsideRoot`。改测试（必要时改测试夹具的根目录取法），让它们在任何临时目录下都稳定；如果你判断是产品代码的问题，修产品代码并在验收记录说明。
   - `LabsWebCaptureTests` 全量 4 次里有 1 次出现 1 项偶发失败（未定位）。连续跑 5 次找出是哪一项，修成稳定（不要靠放宽到失去意义的超时）。
5. **真实站点冒烟**（`Tests/LabsWebCaptureTests/CP7LiveSmokeTests.swift`，仅 `LABS_CP7_LIVE=1` 时运行，否则 `XCTSkip`）：用生产组合（引擎 + 序列化 + 存储写临时目录 + 图层包）抓取：
   - `https://example.com`、`https://www.wikipedia.org`、`https://developer.mozilla.org/zh-CN/` —— 期望双宽成功，记录页面尺寸、节点统计、素材数、警告、耗时；
   - `https://www.zhihu.com` —— 强反爬/需登录站点，期望要么成功要么给出可读的失败或 `partial`，不得挂起、不得留下离屏窗口或半成品目录；
   - 一个含 `<iframe srcdoc>` 与 `about:blank` 子框架的本地页面 —— CP1 的导航策略会拦截非 http(s) 子框架，确认不影响主页面抓取；若导致子框架内容丢失，在不放开主框架规则的前提下允许 `about:blank` / `about:srcdoc` 子框架，并补测试。
   - 每个成功的抓取都导出图层包，并用 `figma-plugin/tests/cp7-validate.mjs`（你新写，Node 内置能力，从 `figma-plugin/code.js` 取出 `validateTree` 及其依赖、用最小 `figma` 桩）校验 `figma-import.json` 能被插件入口接受、节点类型均受支持。
   - 把各站点的桌面/移动首屏缩略图与统计表放进 `docs/evidence/CP7/`。
6. **整页截图核查**：对上面三个成功站点，人工查看整页截图（读图）是否有拼接接缝、固定头部重复、空白段；有问题就修 CP1 的截图实现并补测试。
7. **界面证据**：用真实抓取结果（第 5 步落盘的数据，复制到测试临时目录）渲染离屏快照：历史列表 + 详情（桌面）、详情（移动）、发送到 Figma 的桥接状态，参照 `CP6SnapshotTests` 写法，环境变量 `LABS_CP7_EVIDENCE=<目录>` 时写 PNG 到 `docs/evidence/CP7/`。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsDesign/Capture/**`
- `apps/macos/Sources/LabsDesign/Shell.swift`：只改 `RootView` 注入那一处与 `SidebarView` 的 `groups` / `ForEach` 两处
- `apps/macos/Sources/LabsWebCapture/{Engine,Serialize,Archive,Store,Figma,Bridge}/**`：**只修实测暴露的缺陷**，每处在验收记录逐条写「现象 → 原因 → 修改 → 回归测试」
- `apps/macos/Tests/LabsWebCaptureTests/**`、`apps/macos/Tests/LabsDesignTests/CP6*.swift`、`apps/macos/Tests/LabsDesignTests/CP7*.swift`
- `tests/fixtures/capture/**`、`figma-plugin/tests/cp7-*.mjs`
- `docs/evidence/CP7/**`

## 补充验收

- 除通用验收外：`LabsWebCaptureTests` 全量连续 3 次 0 失败；`LABS_CP7_LIVE=1` 的冒烟结果（含失败站点的原因原文）写进验收记录；`node --test figma-plugin/tests/` 通过。
- 验收记录末尾写「仍需负责人在真机上做的事」：在 Figma 桌面端安装插件、文件导入与实时投递各试一次、内置浏览器登录态抓取。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP7/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP7 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试默认不联网、不读写真实用户数据目录；只有本卡的真实站点冒烟用例在设置环境变量 `LABS_CP7_LIVE=1` 时联网，且只访问下文列出的公开网址，数据写到临时目录。临时文件只放 `apps/macos/.build/cp7-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
