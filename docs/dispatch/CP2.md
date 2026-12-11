你是 Labs Design 项目的开发 agent，任务是 **CP2 · 页面序列化与素材归档**。当前目录是你专用的 git worktree，已经在分支 `cp2-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）要接入网页抓取：抓取网页得到整页截图、可编辑图层结构（`figma-import.json`，格式 `labs-figma-capture/1`，与网页版同构）与素材，存进项目，再存入素材或导入 Figma。规划见 `docs/23-web-capture-migration.md`。集成负责人已完成契约 CP0：新 target `LabsWebCapture`（`apps/macos/Sources/LabsWebCapture/Contracts.swift`，Foundation + WebKit + Network + ImageIO 等系统框架，不依赖界面与其它 Labs 模块）。同一批里 CP1（抓取引擎）、CP2（序列化与素材）、CP3（存储）、CP4（图层包与插件）、CP6（抓取页面）在别的 worktree 并行开发，彼此只经契约里的协议衔接。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）
3. `docs/04-data-model.md` §14（抓取存储）与 §11（项目文件夹与素材）
4. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）与 `apps/macos/Tests/LabsWebCaptureTests/CP0ContractTests.swift`
5. 源实现（只读）：`packages/capture/upstream/dom-serializer.cjs`（本仓库版本，含 SVG 清理加固，**以它为准**）、`packages/capture/archive.mjs`、`packages/capture/upstream/capture-state.cjs` 中 `captureIsolatedRegion`、`packages/capture/capture.mjs` 中 `collectView`；对照参考 `~/Codex/web-to-figma/src/snapshot/dom-serializer.js`、`src/web-import/assets.js`、`src/snapshot/background-capture.js`
6. 导入端如何读这些数据（只读）：`apps/renderer/public/figma-importer/code.js`（`labs-figma-capture/1` 读取与图片解析）

## 要做的事

实现 `PageSerializer`（类名建议 `WKPageSerializer`），放 `apps/macos/Sources/LabsWebCapture/Serialize/` 与 `Archive/`。调用方（CP1）保证页面已加载、已稳定、已冻结、滚回顶部。

1. **注入序列化脚本**：把 `dom-serializer.cjs` 去掉 `module.exports` 后存为 `Resources/scripts/dom-serializer.js`（内容其余保持一致，在 `Resources/SOURCE.md` 登记），用 `callAsyncJavaScript` 调用 `serializeDOM({externalAssets:true, mode:'absolute'})`（参数与网页版 `collectView` 一致），在页面主世界执行（序列化需读页面 DOM；若页面关闭了脚本，验证隔离世界能否完成，并写进验收）。返回值较大，按 JSON 字符串返回（如脚本末尾 `JSON.stringify`）避免桥接类型转换损失。`root` 为空时抛 `CaptureError.loadFailed("浏览器没有捕获到可用页面内容。")`。
2. **标题与小标题**：`document.title`（去空白）；`h1,h2,h3` 文本，去空、最多 32 条（同 `collectView`）。
3. **素材归档**（移植 `archiveDom`）：
   - 收集：`type=='image'` 节点的 `remote || src || 内联 asset 的 data`，删除这三个字段后写回 `src`；`styles.bgImage` 同理写回 `styles.bgImage`。最终值为 `/web-assets/<sha256>.<ext>`。
   - 取字节：`data:` 直接解析；远程图片先在页面内 `fetch`（带凭据，同源或允许跨域时可读），读不到再用 `URLSession` 下载（`Referer` 设为页面网址，Cookie 取自该 WKWebView 的 `httpCookieStore`；下载前做 DNS 公开网络检查，规则同契约 `isReservedIPv4`；单次超时 10 秒；并发 4）。
   - 类型识别按文件头（PNG/JPEG/GIF），其它类型（WebP、AVIF、SVG、BMP、ICO）用 ImageIO / NSImage 解码后转 PNG，最长边缩到 2500 px 以内。单图上限 6 MB，单宽度总量 18 MB（超出抛「超过单个画板的素材大小限制。」与网页版一致）。
   - 键 `<sha256>.<ext>`，值 `CaptureAsset{sha256,mime,data(base64),bytes}`，同字节去重。
   - 失败计数：有失败时在警告加「<n> 个图片或背景无法归档，保留其他可编辑图层。」；最后把 DOM 的 `assets` 清空。
4. **区域截图**（canvas / iframe / video，最多 24 个，面积 > 4,500,000 跳过）：移植 `captureIsolatedRegion` 的隔离脚本，`takeSnapshot(with: rect)` 截取后恢复样式；透明背景尽量保留（`drawsBackground` / `underPageBackgroundColor`，实测写进验收）；写入 `region.file = <sha256>.png` 并加入 assets。失败时加「部分视频、画布或嵌入区域无法保留截图。」并停止；超过 24 个加「动效区域已达到截图上限，文字和其他图层仍可编辑。」。
5. **返回** `SerializedView`：`dom` 为改写后的 DOM JSON 字节；`pageSize` 取 `dom.page.width/height`；`stats`、`fonts`、`warnings` 取自 DOM（`dom.stats`、`dom.fonts`、`dom.warnings` 加上归档警告）。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebCapture/Serialize/**`、`apps/macos/Sources/LabsWebCapture/Archive/**`（新建）
- `apps/macos/Sources/LabsWebCapture/Resources/scripts/dom-serializer.js`，以及 `Resources/SOURCE.md` 中 `dom-serializer.js` 那一行
- `apps/macos/Tests/LabsWebCaptureTests/CP2*.swift`
- `tests/fixtures/capture/serialize/**`
- `docs/evidence/CP2/**`

## 测试

- 在测试里自建离屏 WKWebView（挂屏外窗口）加载 `tests/fixtures/capture/serialize/` 下的本地页面，自己做最小的加载等待即可（CP1 的稳定流程不在本卡）。
- 测试页覆盖：标题与 h1–h3；文字样式（字体、行高、截断）；PNG/JPEG/GIF/WebP/SVG 图片（WebP、SVG 转 PNG）；`data:` 图片；背景图；同一图片引用两次只存一份；超大图片被拒并计入失败警告；渐变、阴影、旋转、flex 容器；表单；canvas 与 iframe 区域截图；含 `<script>` 与事件属性的内联 SVG 被清理（网页版加固行为）。
- 远程下载用可注入的下载器测试（假数据），不联网；DNS 拒绝用可注入解析器测试。
- 结构对照：写清楚与网页版（Chromium）输出因排版引擎不同的预期差异；对节点类型计数、文本集合、图片数做不变量断言。
- 证据：一份测试页的 `SerializedView` 摘要（节点统计、素材清单）写进验收记录。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP2/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP2 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp2-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
