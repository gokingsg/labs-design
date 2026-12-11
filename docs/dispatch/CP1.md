你是 Labs Design 项目的开发 agent，任务是 **CP1 · 网页抓取引擎**。当前目录是你专用的 git worktree，已经在分支 `cp1-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）要接入网页抓取：抓取网页得到整页截图、可编辑图层结构（`figma-import.json`，格式 `labs-figma-capture/1`，与网页版同构）与素材，存进项目，再存入素材或导入 Figma。规划见 `docs/23-web-capture-migration.md`。集成负责人已完成契约 CP0：新 target `LabsWebCapture`（`apps/macos/Sources/LabsWebCapture/Contracts.swift`，Foundation + WebKit + Network + ImageIO 等系统框架，不依赖界面与其它 Labs 模块）。同一批里 CP1（抓取引擎）、CP2（序列化与素材）、CP3（存储）、CP4（图层包与插件）、CP6（抓取页面）在别的 worktree 并行开发，彼此只经契约里的协议衔接。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）
3. `docs/04-data-model.md` §14（抓取存储）与 §11（项目文件夹与素材）
4. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）与 `apps/macos/Tests/LabsWebCaptureTests/CP0ContractTests.swift`
5. 源实现（只读）：`packages/capture/capture.mjs`、`packages/capture/upstream/capture-state.cjs`、`packages/capture/public-network.mjs`；`~/Codex/web-to-figma/src/snapshot/screenshotter.js`（`captureUrl`、`_captureSize`、`_captureFullPage`）、`web-navigation.js`、`capture-state.js`
6. WKWebView 离屏渲染的现成做法（只读）：`apps/macos/Sources/LabsGraphRunner/Executors/Presentation/WebRender/PresentationWebRenderer.swift`

## 要做的事

实现 `WebCaptureEngine`（类名建议 `WKWebCaptureEngine`），放在 `apps/macos/Sources/LabsWebCapture/Engine/`。构造参数注入 `PageSerializer`（CP2 的真实实现在别的分支，你的测试用桩）。

1. **入口**：`capture(_:dataStore:progress:)`。先用 `CaptureURLPolicy.normalize` 复核网址；对主机名做 DNS 解析（`getaddrinfo`，IPv4），任一结果落在 `CaptureURLPolicy.isReservedIPv4` 网段即拒绝（`CaptureError.blocked("网页解析到非公开网络。")`）。按 `request.sizes.viewports` 逐个宽度抓取。
2. **每个宽度一个离屏 WKWebView**：挂在屏外窗口并 `orderFrontRegardless()`，保证真的绘制；尺寸取 `CaptureViewport.size`；移动端设 iPhone Safari 的 `customUserAgent`；`dataStore` 为空时用 `.nonPersistent()`，否则用传入的（内置浏览器模式，复用登录态）。`request.scripts == false` 时关闭 JavaScript（`defaultWebpagePreferences.allowsContentJavaScript = false`），但注入的抓取脚本仍须能执行（用 `WKContentWorld` 隔离世界或 `callAsyncJavaScript(in: .defaultClient)`，自行验证）。拦截新窗口、下载与非 http(s) 导航。
3. **导航**：首次超时 45 秒，可重试的网络错误（超时、连接重置/拒绝、DNS 失败等）重试一次（15 秒），重试前进度报 `.retrying`；重试仍失败报 `「网页连接超时，自动重试后仍未能打开 <域名>，请稍后重试」`（同 web-to-figma 文案）。主文档 HTTP 状态非 2xx/304 报 `「网页无法读取（HTTP <码>）。」`，MIME 不是 HTML 报 `「网址没有返回 HTML 页面。」`（用 `WKNavigationDelegate` 的 `decidePolicyFor navigationResponse` 取状态与 MIME）。整次抓取总时长上限 120 秒，超时按失败处理并清理。
4. **稳定流程**（同 web-to-figma 顺序，脚本放 `Resources/scripts/capture-state.js`，从 `packages/capture/upstream/capture-state.cjs` 改写，并在 `Resources/SOURCE.md` 登记）：
   - 文档开始时注入 `installCaptureClock`（`WKUserScript`，`.atDocumentStart`，仅脚本开启时）；注入一段关闭 `transition`/`animation` 的样式以替代 `prefers-reduced-motion` 模拟（滚动揭示仍需能触发，样式在滚动预加载之后再加或只作用于无限循环动画，自行实测择优并写进验收）。
   - 加载完成后等网络空闲约 500 毫秒（无法直接观测时用 `document.readyState` + 固定等待，上限 5 秒）与 `document.fonts.ready`（上限 5 秒）。
   - `expandPageScrollers`；整页滚动预加载（web-to-figma 的 40 步、每步 180 毫秒、步长随页面变长、滚到底再回顶），之后等 1.2 秒；有 `background-attachment: fixed` 时改为 `scroll`。
   - `freezePage`：页面内部分照搬；源码里的 CDP `Animation.setPlaybackRate` 改为 `document.getAnimations()` 逐个 `pause()`；调用 `__dwCaptureClock.freeze()`（脚本开启时）。
5. **整页截图**：页面高度取 `document.documentElement.scrollHeight`，上限 16384 px（超出截断，并在该宽度警告里加「截图已到尺寸上限，结构仍保留可读取的网页图层。」）。实现方式二选一并实测：把离屏视图高度调到内容高度后单次 `takeSnapshot`；或按视口分段滚动截取再用 Core Graphics 拼接（需处理 fixed/sticky 元素在每段重复）。输出 PNG，像素宽度等于视口宽度（`afterScreenUpdates`、`snapshotWidth` 设成 CSS 像素宽，避免 2 倍图）。缩略图：首屏，宽 400（移动端 195），PNG。
6. **结构**：截图后滚回顶部，调用注入的 `PageSerializer.serialize(_:viewport:)`。
7. **汇总**：生成 `CaptureOutput`：
   - `figmaImport`：`{"format":"labs-figma-capture/1","url":<最终网址>,"title":<桌面标题，空则域名>,"headings":<桌面优先>,"views":{"pc":{"dom":<原样>,"assets":{...}},"mobile":{...}}}`，`dom` 字节原样嵌入（不要解码再编码改变内容；可用 JSONSerialization 拼外层）。
   - `manifest`：字段见契约；`views` 的统计、字体、素材数、警告取自 `SerializedView`；`notes` 用网页版文案（脚本开启：「匿名浏览器快照，保留实际页面结构、字体与素材。需登录的内容需先公开访问。」；关闭：「静态捕获，脚本在本次抓取中关闭。」；内置浏览器模式改为「使用内置浏览器的登录状态抓取，页面内的点击状态不保留。」）；`engine` 写 `WKWebView · macOS <版本>`；`id` 用 UUID 小写。
   - 部分失败：某宽度失败但至少一个成功 → `status = .partial`，`failures` 记「移动端：<原因>」；全部失败 → 抛出第一个失败原因。
8. **取消**：任务取消时停止加载、关闭窗口与视图、抛 `CaptureError.cancelled`；任何退出路径都要释放离屏窗口（测试里断言没有残留窗口）。
9. 进度：按 `CaptureStage` 逐步回调（主线程）。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebCapture/Engine/**`（新建）
- `apps/macos/Sources/LabsWebCapture/Resources/scripts/capture-state.js`，以及 `Resources/SOURCE.md` 中 `capture-state.js` 那一行
- `apps/macos/Tests/LabsWebCaptureTests/CP1*.swift`
- `tests/fixtures/capture/engine/**`（本地测试页面）
- `docs/evidence/CP1/**`

## 测试

- 生产入口必须经网址规则；测试可经 `internal` 初始化参数或测试专用方法加载 `tests/fixtures/capture/engine/` 下的本地 HTML（`loadFileURL`），不得在生产路径放开 file 网址。
- 用例：长页（> 16384 px）截断与警告；懒加载图片在滚动后加载；滚动揭示元素截图时可见；无限动画被冻结（两次截图一致）；内部滚动容器被展开；移动端视口宽 375 与 UA；脚本关闭时页面脚本不执行但抓取仍完成；双宽一成一败得 `partial`；全部失败抛错；取消后无残留窗口；`figma-import.json` 外层结构正确且 `dom` 字节原样；网址被拒（内网 IP、DNS 解析到内网用可注入解析器测）。
- 证据：在 `docs/evidence/CP1/` 放 2–3 张本地测试页的桌面/移动截图。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP1/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP1 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp1-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
