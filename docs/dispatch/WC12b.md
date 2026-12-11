你是 Labs Design 项目的开发 agent，任务是 **WC12b · 来源文案合并断行（WC12 的跟进修正）**。当前目录是你专用的 git worktree，已经在分支 `wc12b-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）的网站画布已经完成 v2（通用区块，白模 → 内容 → 设计 → 交付，导出静态站点），见 `docs/22-website-canvas-migration.md`。负责人 2026-12-11 决定做 v3 修订（docs/22 **§7**）：
- 抽屉去掉大纲，图标栏随阶段变化（白模：模块 · 参考；内容：素材 · 参考；设计：风格 · 素材）；
- 「参考」改为网站画布自己的**网页来源**：输入网址直接采集，可以一开始就「从网页开始」；产品上与侧栏「网页抓取」独立（不读抓取记录、不写 `抓取/`），底层复用 `LabsWebCapture` 的抓取引擎；
- 采集产出四类素材（文案、图标、静态图片、配色）和分段结构；分段结构用来推断白模初稿并填好文案。

集成负责人已完成契约 WC11（都在 main 上，**你不得修改**）：
- `apps/macos/Sources/LabsWebsiteCore/SourceContracts.swift`：来源记录、四类素材、分段结构、提取与推断协议；
- `apps/macos/Sources/LabsWebsiteCore/Contracts.swift`：新增 `WebsiteDragPayload.source`；
- `apps/macos/Sources/LabsDesign/Website/WebsiteContracts.swift` 末尾「网站来源」一节：`WebsiteSource`、`WebsiteSourceStoring`、`WebsiteSourceCapturing`、`WebsiteSourceProgress`；
- `apps/macos/Sources/LabsDesign/Website/WebsiteCanvasModel.swift`：`DrawerPanel.panels(for:)`、`drawerPanels`、`sources`、`sourceState`、`captureSource`、`cancelSourceCapture`、`deleteSource`、`startFromSource`、`importSourceImage`、`sourceText`、`canCaptureSources`、`canInferWireframe`；
- 画板接收来源拖放（`Canvas/WebsiteCanvasInteractions.swift` 的 `WebsiteCanvasDrop`）；
- 存储格式 docs/04 **§16**；模型契约测试 `apps/macos/Tests/LabsDesignTests/Website/WC11/WebsiteSourceModelTests.swift`（读它能看到替身写法）。

同一批 WC12（来源采集与提取）、WC13（白模初稿推断）、WC14（抽屉改版与开始页）在别的 worktree 并行开发，目录互不重叠；WC13、WC14 用手写替身测试，不等 WC12。

## 先读

1. `AGENTS.md`
2. `docs/22-website-canvas-migration.md` §7
3. WC12 已合入 main 的实现：`apps/macos/Sources/LabsWebsiteCore/Sources/**`、测试 `apps/macos/Tests/LabsWebsiteCoreTests/WC12/**`、证据 `docs/evidence/WC12/验收.md` 与 `真实站点.md`
4. 抓取序列化脚本的文本切分方式（只读）：`apps/macos/Sources/LabsWebCapture/Resources/scripts/dom-serializer.js`（`textItems`：一个元素内的文字按渲染行拆成多个 text 节点）

## 问题

真实站点冒烟显示文案按**渲染行**被拆开：example.com 的一段正文变成 3 条（「without needing permission. This is not a service; avoid」「relying on it for testing…」），Wikipedia 的「English / 7,275,000+ / articles」被拆成 3 条导航。用户在素材面板里看到的是碎片，拖到画板上也只是半句话。

## 要做的事（只改提取器）

- 在 `WebsiteSourceExtractor` 生成 `SourceText` 之前，把**同一父元素**里连续的 text 节点按阅读顺序合并成一条：
  - 判定为同一段：同一个父 element 节点下相邻、字号与字重与颜色相同（或差异很小）、上下行距合理（下一行 `y` 在上一行底部之后不超过约 1.6 倍字号）、左边对齐或居中对齐一致；
  - 合并时：CJK 与 CJK 之间直接相连，否则用一个空格；连字符结尾的拉丁词直接相连并去掉连字符；
  - 链接、按钮：同一个 `a` / `button` 元素里的多行文字合并为一条（如「English 7,275,000+ articles」）。
- 合并后再做现有的去重、截断、角色判断与上限；分段结构里的文案 id 同步使用合并后的 id。
- 不改 WC11 契约、不改 `LabsWebCapture`，只改 `apps/macos/Sources/LabsWebsiteCore/Sources/**` 与 WC12 测试。

## 测试与证据

- 新增单测：多行段落合并、CJK 无空格合并、拉丁连字符、链接多行合并、不同字号相邻段不合并、两列并排文字不合并。
- 重跑真实站点冒烟（`LABS_WC12_LIVE=1`），把 `docs/evidence/WC12/真实站点.md` 更新为合并后的结果（example.com 那段应为一条完整句子）；网络不通时写明。
- 跑 WC12、WC13、WC14、WC11 相关测试，0 警告。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebsiteCore/Sources/**`
- `apps/macos/Tests/LabsWebsiteCoreTests/WC12/**`
- `docs/evidence/WC12/**`

## 通用要求

- 不新增依赖；Foundation-only 的 target（`LabsWebsiteCore`）不得 import AppKit / SwiftUI / WebKit。
- 中文文案，无 emoji；界面只用 `LabsTokens` / `LabsUI`（`apps/macos/Sources/LabsDesign/DesignSystem.swift`），禁止硬编码颜色、字号、圆角。
- 不读凭据文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容），不改 HOME / CFFIXED_USER_HOME，不新建或切换钥匙串。
- 不修改：契约文件（上面列出的）、`LabsWebCapture/**`、`Shell.swift`、`App.swift`、`WebsitePage.swift`、`docs/STATUS.md`，以及其他卡的目录。
- 契约缺口：**只有当缺口让你无法按任务卡实现时**才停下，在验收记录里写清缺什么、建议怎么改，提交已完成部分并结束；不挡实现的小缺口、边界情况与建议写进验收记录「交接」，**继续把任务卡做完**。
- 构建：`cd apps/macos && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer && swift build --build-tests`，要求 0 警告；跑你自己的测试与 `WC11`、`WC0` 相关测试（`swift test --filter ...`），不跑全量、钥匙串或账号套件。
- 完成时：在 `docs/evidence/WC12/验收-b.md` 写清做了什么、怎么验的（命令与结果）、改动文件、交接；用一次提交 `WC12b <一句话>` 提交到当前分支。不推送、不合并。
