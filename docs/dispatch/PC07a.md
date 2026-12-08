你是 Labs Design 项目的开发 agent，任务是 **PC07a · 节点体：通用框架与图像类节点**（docs/19 §4 PC07，拆分后的前半）。当前目录是你专用的 git worktree，已经在分支 `pc07a-agent` 上。所有路径都相对当前目录。

## 为什么做（用户反馈，2026-12-08）

用户在冒烟测试里指出：网页版可以**在节点上**直接输入文字、点「生成本节点」、预览结果；原生版目前节点只显示占位摘要，输入和结果都挤在右侧属性栏里，「这个逻辑很不对」。本卡的目标是让原生画布的节点体与网页版一致：在节点上完成输入、生成和结果预览。右侧属性栏保留（网页版也有，显示参数与输出），但不再是唯一的操作入口。

## 先读（按顺序）

1. `AGENTS.md`（硬规则，违反即返工；尤其「mock 必须标注」，以及 SwiftUI 附加规则：只用 `Labs` 令牌与 `Labs*` 组件、UI 层不直接调网络、画布 UI 线程不做重计算）
2. `docs/19-pro-canvas-migration.md`：§0–§3（尤其 §3.2、§3.3、§3.5）与 §4 的 PC07 卡（及 PC07 拆分说明）
3. 画布节点体挂载（PC02）：`apps/macos/Sources/LabsGraphCanvas/Contracts.swift`（`canvas(_:bodyViewFor:)`）、`Render/CanvasBodies.swift`、`Render/CanvasScene.swift`（`bodyFrame` 的计算）、`docs/evidence/PC02/验收.md`（挂载规则：可见且缩放 ≥50% 才挂载）
4. 画布页与运行（已集成）：`Sources/LabsDesign/Graph/CanvasPage.swift`（`CanvasPageModel`：`updateParams`、`apply`、`runNode`、`runs`）、`Graph/CanvasRunController.swift`（`statuses`、`outputs`、`activity`、`CanvasRunEnvironment`）、`Graph/Panels/CanvasRunSection.swift`（`CanvasRunResult.localFile` / `image(for:)`：把 `/api/history/<id>/<file>` 解析为本机文件，已有越界防护）、`Graph/Panels/CanvasInspector.swift`
5. 设计系统：`Sources/LabsDesign/DesignSystem.swift`
6. 网页版源（只读，行为以它为准）：`apps/node-canvas/src/components/SeaNode.jsx`、`M1Body.jsx`、`M2Body.jsx`、`RefineNode.jsx`、`LabNode.jsx`、`CreativeBody.jsx`、`RationaleBody.jsx`、`FusionBody.jsx`、`SeparationBody.jsx`、`VectorizeBody.jsx`、`PaletteBody.jsx`、`StyleBody.jsx`、`CharacterBody.jsx`、`Lightbox.jsx`、`src/flow/useResultAutoSize.js`、`src/App.jsx` 中节点体回调（生成、选用候选、派生节点）与 `src/styles.css` 对应样式；网页版截图 `docs/evidence/T38/`

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsDesign/Graph/Bodies/**`（新增）
- `Sources/LabsDesign/Graph/CanvasPage.swift`：**只允许**在 `CanvasPageModel` 里新增 `canvas(_:bodyViewFor:)` 委托方法（交给 `Bodies/` 里的工厂）以及节点体需要的少量入口方法（例如派生节点、按结果调整节点尺寸），不改已有方法的行为
- `apps/macos/Tests/LabsDesignTests/` 下**新增**文件，文件名以 `CanvasBody` 开头
- `docs/evidence/PC07a/**`、`docs/STATUS.md` 里 PC07 那一行

不归你（需要时停下来在报告里说明）：`LabsGraphCanvas/**`（画布挂载逻辑有缺陷请写明现象与复现，不要自己改）、`LabsGraphRunner/**`、`LabsAlpha/**`、`Graph/Panels/**`、`DesignSystem.swift`、任何 `Contracts.swift`、`Package.swift`。演示文稿类节点体（`SlideStyleBody`、`PresentationBody`、`PresentationPreview`）、素材选择器、运行历史与导出弹窗属于 PC07b，不做。

## 要做的事

1. **节点体框架**（`Bodies/`）：`CanvasPageModel` 实现 `canvas(_:bodyViewFor:)`，按 `defId` 返回 SwiftUI 节点体（`NSHostingView`）。节点体只通过 `CanvasPageModel` 读写：参数改动发 `setParams` 命令（走 `updateParams`），运行走 `runNode`，状态与结果读 `runs.statuses` / `runs.outputs`。UI 层不调网络、不碰执行器。没有专属节点体的节点保持占位摘要。
2. **通用输入输出**（照 `SeaNode.jsx`）：
   - `io.brief`：节点上的多行文本输入（占位文案照源）；
   - `io.image`：选图（`NSOpenPanel`）、拖入图片、缩略图列表与删除，存储形状照源；
   - `io.output`：显示上游结果（候选图网格或文本）；
   - 其它带 `ParamSpec` 的节点，按规格在节点上生成控件。
3. **图像类节点体**：照上面列出的源组件逐个实现。必须包括：
   - 「生成本节点」按钮（等同网页版，调 `model.runNode`），运行中显示进度并可取消；
   - 结果区：状态、说明，以及「模拟」或「真实结果」标记（AGENTS 硬规则 4，二者必须可区分）；
   - 候选图网格：点击放大（`Lightbox`），选用候选写回 `selectedCand`；
   - 派生：例如 M1 候选派生 M2 节点，行为与网页版一致；
   - M2 / 终稿强化的修改指令输入；
   - 融合、分离、矢量化、色板、风格、人物、创意、设计说明等各自的参数与结果展示。
4. **结果自适应尺寸**：照 `useResultAutoSize.js`，结果出现后调整节点高度（`resizeNode` 命令）。如果源的做法不进撤销历史，而现有命令做不到，停下来在报告里说明，不要改 `LabsGraphCore`。
5. **交互正确性**（重点验收）：
   - 在节点体的文本框里输入时，删除键、空格、⌘Z、⌘C、⌘V 只作用于文本，不得删除节点、平移画布或撤销画布操作；
   - 连续输入合并为一个撤销步骤（例如停止输入 300 ms 后或失焦时提交），撤销后文本框内容同步；
   - 节点体里的按钮可以点击，点击不会误触发框选或拖动节点。
6. **性能**：缩略图在后台解码并按显示尺寸降采样，主线程不做图片解码；100 个节点的画布滚动时，节点体挂载与卸载不得卡顿（参照 PC02 的计时方法给出数据）。

## 安全与边界

- 只在当前目录内读写。不得修改当前目录以外的任何文件，不碰 `~` 下的配置。**不得读取 `~/Library/Application Support/Labs Design/`**（用户的真实运行历史）；测试的历史目录建在 `apps/macos/.build/pc07a-tmp/`，结束后删除。
- 不读取任何凭证，不访问钥匙串，不联网，不打开浏览器，不启动打包好的 .app。测试里的 `CanvasPageModel()` 在 XCTest 下自动使用惰性环境；需要回放结果时，照 `Tests/LabsDesignTests/CanvasRunControllerTests.swift`，用 `CanvasRunEnvironment` 注入 `MockAlphaTransport` 与 `tests/fixtures/alpha/image/` 的夹具，结果必须显示「模拟」。
- `apps/node-canvas/` 只读，不新增依赖。应用界面不得用 WKWebView。**禁止硬编码颜色、字号、圆角**，一律用 `Labs.*` 令牌与 `Labs*` 组件（评审项）。文案中文、不用 emoji；英文界面文案照源的中文版。
- 不得修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量，不得创建、切换或删除钥匙串。

## 验收（全部通过才算完成）

```bash
apps/macos/scripts/test-all.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --build-tests --package-path apps/macos 2>&1 | grep -c "warning:"   # 必须输出 0
apps/macos/scripts/build-app.sh
```

- 原有测试不退化（以合入时 main 的数量为基线，当前 242 项），构建零警告，打包成功。
- 测试：
  - 各节点体能挂载；
  - 在 `io.brief` 节点体里改文字会产生正确的 `setParams`，连续输入只产生一个撤销步骤；
  - 文本框聚焦时，删除键不删除节点（用键盘事件模拟）；
  - 「生成本节点」触发 `runNode` 且运行中状态正确；
  - 回放结果在节点体里显示「模拟」与候选数量；
  - 选用候选写回 `selectedCand`；
  - M1 派生 M2 后的节点与连线与源一致；
  - 结果出现后节点高度按源规则调整；
  - 令牌检查：扫描 `Graph/Bodies/**`，不得出现 `Color(hex:`、`Color(red:`、`NSColor(red:`、`.font(.system(size:` 一类硬编码（列出你检查的模式）。
- 快照：在 `docs/evidence/PC07a/` 用离屏渲染输出 100% 缩放下的截图：
  - 「输入 · Brief 文本 → M1 → 输出 · 结果」三节点链：未运行、运行中、回放结果三态；
  - M2 与融合各一张；
  - 和 `docs/evidence/T38/` 或用户提供的网页版截图（Brief 输入框、「生成本节点」按钮在节点上）并排说明差异。
- 写 `docs/evidence/PC07a/验收.md`：
  - 做了什么、如何验证（命令与测试数量）；
  - 没验证什么，明确写「未做真实平台调用与实机手势验证」；
  - 与源组件逐项对照表（源组件 → Swift 实现 → 差异）；
  - 留给 PC07b 的项。
- 更新 `docs/STATUS.md` 的 PC07 行（写明 PC07a 部分）。

## 卫生要求

- 临时文件只放 `apps/macos/.build/pc07a-tmp/`，不写 `/tmp`。
- 不要用 `timeout` 之类的命令包裹测试。如果测试卡住被你中断，必须清理本 worktree 残留的 `xctest` 进程（只杀命令行路径含当前目录的那些）。

## 收尾

- 在当前分支提交，可以分几次。提交信息格式 `PC07a <一句话中文>`，末尾加一行空行和 `Co-Authored-By: pi agent <noreply@local>`。
- 允许在本 worktree 执行 `git add` / `git commit`（会写入主仓库 `.git/worktrees/` 元数据，属于允许范围）。不要推送、不要合并、不要切换分支、不要改 git 配置。
- 中途不要停下来做阶段汇报，完成全部验收后再结束本轮。最终回复用中文写一份简短报告：完成项、未完成项及原因、需要集成负责人决定的事、验收命令的实际输出摘要。
