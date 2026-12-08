你是 Labs Design 项目的开发 agent，任务是 **PC05b · 演示文稿链执行器**（docs/19 §4）。当前目录是你专用的 git worktree，已经在分支 `pc05b-agent` 上。所有路径都相对当前目录。

## 先读（按顺序）

1. `AGENTS.md`（硬规则，违反即返工；尤其第 4 条「mock 必须标注」、第 7 条与 SwiftUI 附加规则第 3 条「WKWebView 只作 HTML 渲染器，只加载本地文件，拦截其它导航」）
2. `docs/19-pro-canvas-migration.md`：§0–§3（尤其 §3.3、§3.4、§3.6、§3.7、§3.8）、§2 的 D4/D6，以及 §4 的 PC05b 卡
3. 已完成模块（契约以代码为准）：
   - `apps/macos/Sources/LabsGraphRunner/Contracts.swift`（`RunContext` 已含 `credentials`，修订三）、`Local/RunnerResources.swift`（PC09 资源定位器）与 `Resources/layouts/`、`Resources/design-md/`
   - `apps/macos/Sources/LabsAlpha/`（PC04：`AlphaTransport`、`MockAlphaTransport`）与 `tests/fixtures/alpha/README.md`
   - `apps/macos/Sources/LabsGraphCore/NodeCatalog.generated.swift`、`GraphTemplates.generated.swift`（模板「品牌演示」`labs-presentation`）
4. 交接记录：`docs/evidence/PC04/验收.md`（「交接项」：presentation 令牌对应 chatflow 29458，仅项目 4076）、`docs/evidence/PC09/验收.md`
5. `docs/STATUS.md` 中「PC · 专业画布原生迁移」一节

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsGraphRunner/Executors/Presentation/**`（WKWebView 相关代码只能放 `Executors/Presentation/WebRender/`，§3.8-2）
- `apps/macos/Tests/LabsGraphRunnerTests/` 下**新增**文件，文件名以 `Presentation` 开头（不要改已有文件）
- `tests/fixtures/alpha/presentation/**`（回放夹具放这个子目录，§3.8-3）
- `docs/evidence/PC05b/**`
- `docs/STATUS.md` 里 PC05b 那一行

`Runner/`、`Executors/Image/` 由 PC05a 并行开发（调度器、凭证回退、历史存档读写都在那边），`Local/`、`Resources/`、任何 `Contracts.swift`、`Package.swift` 都不归你。需要改它们时，停下来在最终报告里说明原因，不要自己改。和 PC05a 重复的小工具（例如上传前取图）在你的目录里各写一份，集成时再合并，不要去引用 PC05a 尚未合并的代码。

## 安全与边界

- 只在当前目录内读写。不得修改当前目录以外的任何文件，不碰 `~` 下的配置。
- `apps/node-canvas/` 是只读参考源，行为以它为准，不得修改。不新增依赖。
- **不读取任何真实凭证**；**测试不得访问真实网络**，一律用 `MockAlphaTransport` 回放。没有 Alpha 账号（D6），不做真实调用，也不得宣称真实可用。回放结果一律 `mock = true`，夹具 `notes` 写明「手写样例，不是真实平台输出」。
- 模型生成的 HTML 是**不可信内容**：只能在 WKWebView 里以本地文件或 `loadHTMLString(_:baseURL: nil)` 方式加载；禁用 JavaScript（与网页版 `sandbox=""` 一致）；用 `WKContentRuleList` 或导航代理拦截一切非 `file:`/`data:`/`about:` 请求；不得在 Swift 侧执行其中的脚本。
- 日志与证据里不得出现令牌原文（打码为前 4 位加 `…`）。文案中文、不用 emoji。

## 先确认范围（已核对，照此执行）

画布上的三个演示文稿节点走的链路是：

| 节点 | 角色 | 前端 | 服务端 |
|---|---|---|---|
| `design.slideStyle`（PPT · 样式探索） | slideStyle | `src/flow/slideStyle.js` → `/api/slide-style/run` | `server/slide-style.js` `createSlideStyleService({mode:'library'})`，适配器见 `server/index.js` 约 622–643 行 `slideStyleAdapters` |
| `design.slideStyleAuto`（PPT · 风格自拟） | slideStyleAuto | 同上 → `/api/slide-style-auto/run` | 同一服务 `mode:'auto'` |
| `design.presentation`（生成 · PPT 演示文稿） | deck | `src/flow/presentation.js` → `/api/deck/run` | `server/deck.js` `createDeckService`，读上游样式节点存在历史目录里的结果（`loadStyle`、`findFile`） |

辅助：`shared/slide-style.js`（`pageDocument`、`pageAssetKeys`、校验与上限）、`shared/deck.js`（`validateDeckRequest`、`DECK_LIMITS`）、`shared/deck-layouts.json`（52 种版式，已打包在 `Resources/layouts/`）、`shared/slide-style-skeletons.json`、`shared/design-md/`（风格库）、`server/workflow-stream.js`（流式结果里的节点输出收集）。

`server/presentation.js`、`presentation-fast.js`、`presentation-quality.js`、`presentation-render.js`、`presentation-archive.js`、`presentation-agent.js` 属于 `/api/presentation/run`，画布前端（`src/`）没有调用，**不移植**；在证据里列出这一结论与核对方法（grep 结果）。如果你核对后发现画布确实调用了它们，停下来在报告里说明。

## 要做的事

1. **三个执行器**（实现 `NodeExecutor`）：照上表移植服务逻辑。请求校验与上限、风格库抽样（`pickStyles`，随机数可注入以便测试）、`specFromFields`、页面骨架、上传参考图、调用工作流（照源用流式或非流式）、下载素材（源有一次重试）、结果解析、错误文案，**严格照源**。凭证从 `context.credentials.credential(role:project: context.projectId)` 取，取不到报源文案的错误。
2. **样式结果存档与读取**：样式节点把方案（plan 字段、DESIGN.md、关键页、封面图）存进 `context.historyDirectory/<historyId>/`，deck 节点按 `{historyId, direction}` 读回（`loadStyle`）。文件名与 `meta.json` 字段照源，保证新旧互读。
3. **版式**：通过 `RunnerResources` 读取 52 种版式与骨架；版式选择逻辑照 `deck.js`（`KEY_LAYOUT`、`SHARED_EXAMPLES` 等）。
4. **HTML 组装**：照 `pageDocument` 生成每页完整文档（主题 CSS、页面 HTML、素材内联为 data URL）；保留源的大小上限（例如 `VAR_LIMIT`）。
5. **WebRender**（`Executors/Presentation/WebRender/`）：一个只加载本地内容的 WKWebView 渲染器，提供离屏快照（给定宽高输出 PNG），供证据截图与后续 PC07 的预览使用。必须：禁用 JavaScript；拦截所有外部请求并计数；超时与失败给中文错误。

## 验收（全部通过才算完成）

```bash
apps/macos/scripts/test-all.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --build-tests --package-path apps/macos 2>&1 | grep -c "warning:"   # 必须输出 0
```

- 原有 93 项测试不退化，构建零警告。
- 每个执行器至少一个回放成功测试与一个失败测试（平台报错或凭证缺失），断言发给平台的输入（`MockAlphaTransport.calls`）与源一致、结果 `mock = true`。
- 纯函数黄金样例：用 `node` import 源 `shared/slide-style.js`、`shared/deck.js` 与 `server/slide-style.js` 的纯函数（`pickStyles` 用固定随机序列、`specFromFields`、`pageDocument`、`validate*`），导出输入输出 JSON 到 `tests/fixtures/alpha/presentation/`，Swift 逐项比对一致。导出脚本也放在该目录。
- 模板「品牌演示」整链在回放下跑通：样式节点 → 存档 → deck 节点读回并生成页面。
- WebRender 测试：加载一份含外部图片、外部脚本、外部样式表和跳转链接的 HTML，断言外部请求全部被拦截、脚本未执行、快照 PNG 尺寸正确。在 `docs/evidence/PC05b/` 放 2–3 张回放生成页面的快照。
- 写 `docs/evidence/PC05b/验收.md`：做了什么、如何验证（命令与测试数量）、没验证什么（明确写「未做真实平台调用，原因 D6」）、与源逐项对照表（源函数 → Swift 实现 → 差异）、不移植 `presentation*.js` 的结论与核对方法。
- 更新 `docs/STATUS.md` 的 PC05b 行。

## 卫生要求

- 临时文件只放 `apps/macos/.build/pc05b-tmp/`，不写 `/tmp`；测试的历史目录也建在那里或 XCTest 临时目录，结束后删除。
- 不要用 `timeout` 之类的命令包裹测试。如果测试卡住被你中断，必须清理本 worktree 残留的 `xctest` 进程（只杀命令行路径含当前目录的那些）。

## 收尾

- 在当前分支提交，可以分几次。提交信息格式 `PC05b <一句话中文>`，末尾加一行空行和 `Co-Authored-By: pi agent <noreply@local>`。
- 允许在本 worktree 执行 `git add` / `git commit`（会写入主仓库 `.git/worktrees/` 元数据，属于允许范围）。不要推送、不要合并、不要切换分支、不要改 git 配置。
- 最终回复用中文写一份简短报告：完成项、未完成项及原因、需要集成负责人决定的事、验收命令的实际输出摘要。
