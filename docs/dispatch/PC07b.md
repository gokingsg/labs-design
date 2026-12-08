你是 Labs Design 项目的开发 agent，任务是 **PC07b · 节点体：演示文稿类、运行历史、导出与素材选择**（docs/19 §4 PC07，拆分后的后半）。当前目录是你专用的 git worktree，已经在分支 `pc07b-agent` 上。所有路径都相对当前目录。

## 先读（按顺序）

1. `AGENTS.md`（硬规则，违反即返工；尤其「mock 必须标注」、SwiftUI 附加规则第 3 条：WKWebView 只作 HTML 渲染器、只加载本地内容）
2. `docs/19-pro-canvas-migration.md`：§0–§3、§4 的 PC07 卡（含拆分说明）
3. PC07a 已完成的节点体框架：`Sources/LabsDesign/Graph/Bodies/**` 与 `docs/evidence/PC07a/验收.md`（「留给 PC07b」一节）。新节点体沿用同一套工厂、提交与运行方式，不要另起一套。节点高度由 `Bodies/CanvasBodyHeights` 离屏测量 `CanvasNodeBody(measuring: true)` 得出（集成后补）：新节点体在量高模式下必须给出完整、有限的内容高度（不要用无限扩展的布局），测试里断言默认尺寸下不进紧凑态。
4. 已集成：
   - `Graph/CanvasPage.swift`、`Graph/CanvasRunController.swift`
   - `Graph/Integration/`（PC08：数据目录、当前 Labs 项目、运行记录）
   - `Sources/LabsGraphRunner/Executors/Presentation/`（PC05b：`DeckExecutor`、`SlideStyleExecutor`、样式与 deck 存档格式；`WebRender/PresentationWebRenderer`：禁用脚本、拦截外部请求、离屏 PNG 快照）
   - `Executors/Image/HistoryArchive.swift`（PC05a：历史目录读取，等价于 `historyItemToJson`）
   - `Store.swift` 的 `WorkspaceStore`（项目与素材，只读）
5. 网页版（只读，行为以它为准）：`apps/node-canvas/src/components/SlideStyleBody.jsx`、`PresentationBody.jsx`、`PresentationPreview.jsx`、`AssetPicker.jsx`、`HistoryDialog.jsx`、`ExportDialog.jsx`、`src/App.jsx` 中对应回调、`src/styles.css`

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsDesign/Graph/Bodies/**`：新增文件；对 PC07a 的工厂只做注册新节点体的小改
- `Graph/Panels/CanvasToolbar.swift`：只改「运行历史」按钮（启用并打开历史面板）
- `apps/macos/Tests/LabsDesignTests/` 下新增文件，文件名以 `CanvasBody` 开头
- `docs/evidence/PC07b/**`、`docs/STATUS.md` 里 PC07 那一行
- 授权新增 `Graph/Integration/CanvasProjectAssets.swift`（只读项目素材，集成裁定 2026-12-08）

不归你：`LabsGraphRunner/**`（渲染器和存档读取只调用公开接口；有缺陷停下来报告）、`LabsGraphCanvas/**`、`LabsGraphCore/**`、`LabsAlpha/**`、`Graph/Integration/**`、`Graph/CanvasPage.swift`（需要新入口时停下来说明）、`Settings/**`、任何 `Contracts.swift`、`Package.swift`。

## 要做的事

1. **样式探索 / 风格自拟节点体**（`design.slideStyle`、`design.slideStyleAuto`，照 `SlideStyleBody.jsx`）：
   - 节点上输入 brief；
   - 「生成本节点」；
   - 方案卡片：名称、色板、字体、关键页缩略图；
   - 选用方案，写回参数，与源一致；
   - 部分失败时保留已完成的方案（PC05b 已支持）。
2. **演示文稿节点体**（`design.presentation`，照 `PresentationBody.jsx`、`PresentationPreview.jsx`）：
   - 页数等参数、「生成本节点」；
   - 页面缩略图网格，用 `PresentationWebRenderer` 在后台生成 PNG 快照，并缓存到该次 deck 的历史目录；
   - 点击放大看单页，可左右翻页；
   - 「在访达中显示」整套 `deck.html`。
   - **安全**：模型生成的 HTML 是不可信内容。只通过 `PresentationWebRenderer` 渲染成图片，节点体和放大视图显示的都是 PNG。不在应用界面里嵌入可交互的 WKWebView。
3. **运行历史**（工具栏「运行历史」，照 `HistoryDialog.jsx`）：
   - 列出历史目录里的运行（时间、模块、候选数、是否模拟），读取用 PC05a 的 `HistoryArchive`；
   - 「恢复」把某次结果放回节点，或新建节点，行为照源；
   - 存档损坏或缺文件时如实提示。
4. **导出**（照 `ExportDialog.jsx`）：把所选候选图或演示文稿导出到用户选择的位置（`NSSavePanel` / `NSOpenPanel`），文件名规则照源。
5. **素材选择器**（照 `AssetPicker.jsx`）：
   - `io.image` 节点体增加「从项目素材选择」，数据来自 `WorkspaceStore` 当前 Labs 项目的素材（只读）；
   - 示例数据照常标「示例」；
   - 没有素材时显示空态。

## 安全与边界

- 只在当前目录内读写。不碰 `~` 下的配置。**测试不得读写 `~/Library/Application Support/Labs Design/`**，历史与数据目录一律注入 `apps/macos/.build/pc07b-tmp/`。
- 不读取凭证、不访问钥匙串、不联网、不启动 .app。回放用 `tests/fixtures/alpha/presentation/` 与 `image/`，结果必须显示「模拟」。
- `apps/node-canvas/` 只读，不新增依赖。禁止硬编码颜色、字号、圆角。文案中文、不用 emoji。
- 不得修改 `HOME`、`CFFIXED_USER_HOME`，不得创建、切换或删除钥匙串。

## 验收（全部通过才算完成）

```bash
apps/macos/scripts/test-all.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --build-tests --package-path apps/macos 2>&1 | grep -c "warning:"   # 必须输出 0
apps/macos/scripts/build-app.sh
```

- 原有测试不退化，构建零警告，打包成功。
- 测试：
  - 「品牌演示」模板在回放下：样式节点体生成方案 → 选用 → deck 节点体生成页面 → 缩略图来自 PNG 快照（断言没有挂载 WKWebView 到界面层级）；
  - 历史面板列出回放写出的运行并能恢复；
  - 存档缺文件的提示；
  - 导出文件名；
  - 素材选择写回 `io.image` 参数；
  - 令牌检查：扫描你新增的文件。
- 快照：在 `docs/evidence/PC07b/` 放这几张截图：样式方案、演示页缩略图、放大视图、历史面板、素材选择器；与网页版说明差异。
- 写 `docs/evidence/PC07b/验收.md`：
  - 做了什么、如何验证（命令与测试数量）；
  - 没验证什么：写明「未做真实平台调用」；
  - 与源逐项对照表。
- 更新 `docs/STATUS.md` 的 PC07 行（补上 PC07b 部分）。

## 卫生要求

- 临时文件只放 `apps/macos/.build/pc07b-tmp/`，不写 `/tmp`。
- 不要用 `timeout` 之类的命令包裹测试。如果测试卡住被你中断，必须清理本 worktree 残留的 `xctest` 进程（只杀命令行路径含当前目录的那些）。

## 收尾

- 在当前分支提交，可以分几次。提交信息格式 `PC07b <一句话中文>`，末尾加一行空行和 `Co-Authored-By: pi agent <noreply@local>`。
- 允许 `git add` / `git commit`。不要推送、合并、切换分支，也不要改 git 配置。
- 中途不要停下来做阶段汇报，完成全部验收后再结束本轮。最终回复用中文写一份简短报告：完成项、未完成项及原因、需要集成负责人决定的事、验收命令的实际输出摘要。
