你是 Labs Design 项目的开发 agent，任务是 **CP8 · 网页抓取导入保真度对齐 web-to-figma**。当前目录是你专用的 git worktree，已经在分支 `cp8-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用的网页抓取（CP0–CP7，见 `docs/23-web-capture-migration.md`）已合入 main，负责人在 Figma 桌面端实测了 `https://example.com`：

- 插件能导入出桌面、移动两个画板，但**样式与原网页差别很大**：最明显的是正文字形被压窄（像紧缩体），整行宽度只有网页里的约四分之三，换行和行距也对不上。
- 负责人在源项目 `~/Codex/web-to-figma` 里做过大量实测与修正，要求以它的效果为准。

已知事实（集成负责人已核对，请先自行复核）：

1. **插件重建代码与源项目同一版本**：`figma-plugin/code.js` 的重建逻辑就是 web-to-figma `figma-plugin/code.js`（`RENDERER_VERSION = "web-to-figma-2026.11.18.2"`）的离线版，差异只在取数方式（`diff -w` 约 170 行：离线素材表代替 HTTP 取图、`svg:` 外部矢量已由捕获端栅格化、`stagedFrames` 失败回滚、`validateTree` 入口校验）。
2. **DOM 序列化脚本几乎相同**：`apps/macos/Sources/LabsWebCapture/Resources/scripts/dom-serializer.js` 与源项目 `src/snapshot/dom-serializer.js` 只差 SVG 清理一段与 `module.exports` 一行。
3. **真正的差别在抓取端与环境**：
   - Labs 用 WKWebView（WebKit），源项目用 puppeteer 驱动内置 Chromium。两者的字体解析、文字度量、`getComputedStyle` 结果、图片解码都可能不同。
   - 源项目 `src/snapshot/screenshotter.js`（`_captureSize` 等）在序列化前后做了大量页面准备，`background-capture.js`、`web-import/assets.js`、`web-import/image-service.js`（插件经 `/api/figma-image` 把 webp/avif 等转成 Figma 能吃的格式）、`web-navigation.js` 也各有处理；Labs 的 `Engine/`、`Archive/`、`capture-state.js` 只移植了一部分。
4. **字体疑点**（集成负责人的推测，未在 Figma 里证实）：
   - 抓到的正文 `fontFamily` 是 `system-ui`，插件映射到 `SF Pro`。本机 `/Library/Fonts` 装的是 `SF Pro Display` / `SF Pro Text` 两个家族，没有名为 `SF Pro` 的家族；Figma 里是否另有 `SF Pro`（例如系统 `SFNS.ttf` 的宽度变体）未知。
   - `pickStyle` 只按字重挑样式，同字重时取列表里第一个。如果某个家族同时有 `Compressed Regular` / `Condensed Regular` / `Expanded Regular` / `Regular`，按字母序会先挑到 `Compressed Regular`，正好解释「字形被压窄」。
   - 回退链 `system-ui → SF Pro → sans-serif → Inter` 在缺 `SF Pro` 时会落到 `Inter`，也会让行宽与网页不符。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）、`docs/04-data-model.md` §14、`docs/evidence/CP7/验收.md`
3. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）
4. Labs 抓取端：`apps/macos/Sources/LabsWebCapture/{Engine,Serialize,Archive,Figma}/`、`Resources/scripts/`
5. 插件：`figma-plugin/code.js`、`figma-plugin/ui.html`、`figma-plugin/tests/`
6. 源项目（**只读**）：`~/Codex/web-to-figma/src/snapshot/*.js`、`src/web-import/*.js`、`src/figma/*.js`、`figma-plugin/code.js`、`tests/`、`AGENTS.md`、`README*`、`docs/`（如有）。重点找它针对实测问题做过的修正（注释、测试用例名、提交说明里的「修正 / 回归」）。

## 要做的事

1. **建立对拍工具**（`apps/macos/scripts/cp8-compare/`，Node 脚本，只用 Node 内置能力与源项目已有的 `node_modules`，不新增依赖）：
   - 用源项目的 `Screenshotter`（`require('<HOME>/Codex/web-to-figma/src/snapshot/screenshotter.js')`，按它自己的构造参数）在**临时目录**里抓取同一网址的桌面与移动视图，取出它交给插件的 DOM（与 Labs `figma-import.json` 里 `views.<pc|mobile>.dom` 同构）。**不得在源项目目录里写入任何文件**；如果它的实现只能写进自身目录，改为把需要的模块按原样拷到 `apps/macos/.build/cp8-tmp/` 再运行，并记录来源。
   - 用 Labs 的生产组合抓同一网址（可复用 CP7 的冒烟测试写法，环境变量 `LABS_CP8_LIVE=1` 时才联网），导出 `figma-import.json`。
   - 对比两份 DOM，输出报告：
     - 节点总数与各类型数；
     - 文字节点逐条对照：文本、`fontFamily`、`fontFallbacks`、`fontSize`、`fontWeight`、`lineHeight`、`letterSpacing`、`rect`；
     - 图片与背景：数量、尺寸、格式、缺失项；
     - 页面尺寸。
   - 列出差异最大的前 20 项。
2. **对拍站点**：`https://example.com`、`https://www.wikipedia.org`、`https://developer.mozilla.org/zh-CN/`、`https://github.com`、`https://www.apple.com.cn`。报告写进 `docs/evidence/CP8/`。
3. **逐项对照源项目的抓取端处理**，在验收记录里写一张表：源项目每个页面准备 / 素材 / 图片转换步骤 → Labs 是否已有 → 差异 → 本卡处理（移植 / WebKit 下不适用及原因 / 留待后续）。
4. **修差异**，优先级：
   1. 字体解析（插件端，`figma-plugin/code.js`）：
      - `pickStyle` 在同字重候选里优先选不带宽度词（`Compressed`、`Condensed`、`Expanded`、`Narrow`、`Wide`、`Extended`）的样式；只有网页的 `font-stretch` 明确要求时才选宽度变体（如序列化结果里没有 `font-stretch`，就一律不选宽度变体）。
      - 系统字体映射在目标家族缺失时按顺序尝试候选：`system-ui` / `-apple-system` / `BlinkMacSystemFont` → `SF Pro` → 字号小于 20 时 `SF Pro Text` 否则 `SF Pro Display` → 另一个 → `Helvetica Neue` → `Inter`。`ui-monospace` / `monospace` → `SF Mono` → `Menlo` → `Roboto Mono`。
      - 回退时在插件日志里写清「网页字体 → Figma 实际用的家族与样式」。
      - 写 `figma-plugin/tests/cp8-fonts.test.mjs`：从 `code.js` 取出字体函数，用伪造的字体表覆盖「只有 SF Pro Display/Text」「SF Pro 带宽度变体且字母序在前」「什么都没有只有 Inter」三种情形。
   2. 抓取端：WebKit 与 Chromium 在 `getComputedStyle`、文字矩形、图片取值上的差异导致的数据不一致（以对拍报告为准），在 `Engine/`、`Serialize/`、`Archive/`、`capture-state.js` 里修。`dom-serializer.js` 只能在拷来的原样上加 WebKit 兼容处理，每处加注释说明原因，并登记在 `Resources/SOURCE.md`。
   3. 图片格式：确认 webp / avif / svg 背景等在离线图层包里能被 Figma `createImage` 接受（Figma 只接受 PNG / JPEG / GIF）；不能的，在抓取端用 ImageIO 转成 PNG。
5. **改完后重跑对拍**，验收记录里给出改前改后两组数字。最低要求：example.com 桌面视图的文字节点里，Labs 与源项目的 `fontFamily`、`fontSize`、`lineHeight` 一致，`rect.w` 相差不超过 2%；其余站点的节点总数相差不超过 15%（超出的逐条解释）。
6. 三份插件代码保持一致：`figma-plugin/code.js`、`apps/macos/Sources/LabsWebCapture/Resources/figma-importer/code.js`、`apps/renderer/public/figma-importer/code.js`（后者只同步重建逻辑；它是网页版的文件导入插件，没有桥接）。

## 写作用域（只能改这些）

- `figma-plugin/code.js`、`figma-plugin/tests/cp8-*.mjs`
- `apps/macos/Sources/LabsWebCapture/Resources/figma-importer/code.js`、`apps/renderer/public/figma-importer/code.js`
- `apps/macos/Sources/LabsWebCapture/{Engine,Serialize,Archive,Figma}/**`、`apps/macos/Sources/LabsWebCapture/Resources/scripts/**`、`apps/macos/Sources/LabsWebCapture/Resources/SOURCE.md`
- `apps/macos/Tests/LabsWebCaptureTests/CP8*.swift`
- `apps/macos/scripts/cp8-compare/**`
- `tests/fixtures/capture/**`
- `docs/evidence/CP8/**`

不要改 `figma-plugin/ui.html`、`manifest.json`、`Bridge/`、`Store/`、`LabsDesign/Capture/`。

## 验收

1. `swift test --package-path apps/macos --filter "CP1|CP2|CP4|CP7|CP8|CP0ContractTests"` 全部通过。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0。
3. `node --test figma-plugin/tests/` 通过；三份 `code.js` 的重建部分一致（写进验收记录的命令）。
4. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
5. `docs/evidence/CP8/验收.md`：
   - 对拍报告（改前 / 改后）与差异解释；
   - 第 3 步的对照表；
   - 每处修改按「现象 → 原因 → 修改 → 回归测试」逐条写；
   - **没验证什么**（尤其是：没有在真实 Figma 里看效果）；
   - 末尾「交接」写给集成负责人，以及「仍需负责人在 Figma 里核对的项目」：列出最值得肉眼对比的站点与区域。
   
   不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP8 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。

若发现契约（`Contracts.swift`、`docs/23` §3、`docs/04` §14 的 `figma-import.json` 结构）需要改，或某项差异必须换 Chromium 才能消除，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约，不要引入 Chromium。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`。
- 源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` **只读**：可以 `require` 运行源项目代码，但输出只能写到 `apps/macos/.build/cp8-tmp/`；不在源项目里安装依赖、不改文件、不生成缓存。本仓库 `packages/capture/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 不读写真实用户数据目录（`~/Library/Application Support/Labs Design`、`~/Library/Application Support/web-to-figma`、`~/Documents/Labs Design`）。
- 测试默认不联网；只有设置 `LABS_CP8_LIVE=1` 的对拍用例与对拍脚本联网，且只访问上面列出的公开网址。临时文件只放 `apps/macos/.build/cp8-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 启动的 `xctest`、Chromium 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
