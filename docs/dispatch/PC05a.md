你是 Labs Design 项目的开发 agent，任务是 **PC05a · Runner 与图像类执行器**（docs/19 §4）。当前目录是你专用的 git worktree，已经在分支 `pc05a-agent` 上。所有路径都相对当前目录。

## 先读（按顺序）

1. `AGENTS.md`（硬规则，违反即返工；尤其第 4 条「mock 必须标注」）
2. `docs/19-pro-canvas-migration.md`：§0–§3（尤其 §3.3、§3.4、§3.6、§3.7、§3.8）、§2 的 D6，以及 §4 的 PC05a 卡
3. 已完成模块（契约以代码为准）：
   - `apps/macos/Sources/LabsGraphRunner/Contracts.swift`（`RunContext` 已含 `credentials`，修订三）与 `Local/`（PC09：`LocalNodeExecutor` 处理 `io.*` 与 `design.palette`）
   - `apps/macos/Sources/LabsGraphCore/GraphRules.swift`（PC01：`executionGraph`、`executionEdges`、`topoSort`）、`NodeCatalog.generated.swift`、`GraphTemplates.generated.swift`
   - `apps/macos/Sources/LabsAlpha/`（PC04：`AlphaTransport`、`MockAlphaTransport`、`KeychainCredentialStore`）与 `tests/fixtures/alpha/README.md`
4. 交接记录：`docs/evidence/PC01/验收.md`、`docs/evidence/PC04/验收.md`（「交接项」一节）、`docs/evidence/PC09/验收.md`
5. `docs/STATUS.md` 中「PC · 专业画布原生迁移」一节

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsGraphRunner/Runner/**`
- `apps/macos/Sources/LabsGraphRunner/Executors/Image/**`
- `apps/macos/Tests/LabsGraphRunnerTests/` 下**新增**文件（不要改已有文件）
- `tests/fixtures/alpha/image/**`（回放夹具放这个子目录，§3.8-3；根目录两份不动）
- `docs/evidence/PC05a/**`
- `docs/STATUS.md` 里 PC05a 那一行

`Executors/Presentation/**` 由 PC05b 并行开发，`Local/`、`Resources/`、任何 `Contracts.swift`、`Package.swift`、`LabsGraphCore`、`LabsAlpha` 都不归你。需要改它们时，停下来在最终报告里说明原因，不要自己改。

## 安全与边界

- 只在当前目录内读写。不得修改当前目录以外的任何文件，不碰 `~` 下的配置。
- `apps/node-canvas/` 是只读参考源，行为以它为准，不得修改。不新增依赖。
- **不读取任何真实凭证**（`*.env`、`node-canvas.env`、Keychain 里非本测试创建的条目、`~/.codex`、`~/.pi`）。**测试不得访问真实网络**：一律用 `MockAlphaTransport` 回放。没有 Alpha 账号（D6），不做真实调用，也不得宣称真实可用。
- 回放产生的结果一律 `mock = true`；夹具 `notes` 写明「手写样例，不是真实平台输出」。
- Runner 目录不得 import AppKit / WebKit / SwiftUI（`test-all.sh` 会检查）。图像压缩等需要 AppKit 的能力，调用 PC09 在 `Local/` 里已有的公开函数。
- 日志与证据里不得出现令牌原文（打码为前 4 位加 `…`）。文案中文、不用 emoji。

## 要做的事

### 1. WorkflowRunner（`Runner/`）

参考 `src/flow/engine.js` 的 `run`、`runNode`、`collectInputs`、`envelope`，`src/App.jsx` 的 `runFlow` 与节点上的「生成本节点」流程，`src/flow/realRun.js`、`m1Run.js`、`referenceJobs.js`。

网页版有两种运行，原生端都要有：

- **模拟试跑**（工具栏「模拟试跑」，`engine.js run`）：整图按拓扑序串行，**不调用 Alpha**。逐分支照搬 `runNode`：`io.*` 交给 `LocalNodeExecutor`；`design.presentation` / `design.palette` 报错「请使用节点内的生成按钮；本地 mock 运行不会调用 PPT 或取色。」；`lab` 类与 fusion/separate/vectorize/slideStyle/slideStyleAuto、`module`、`deterministic`、旧 AI 原子节点各自的 mock 占位与 notes 文案原样；历史恢复节点（`params.restoredFrom`）回放已存素材。结果一律 `mock = true`（确定性摘要类节点如源码不是 mock，就照源）。汇总 `{ok, total, failed, review, skipped}` 与源一致。
- **真实运行**：单节点运行（等同节点上的「生成本节点」，这是网页版真实生成的唯一入口）与整图真实运行（原生新增，按拓扑序调度）。按 `NodeDefinition.executor` 分派：`.local` → `LocalNodeExecutor`，`.alpha(role:)` → 执行器表里该角色的执行器，`.unavailable` → `UnavailableExecutor`。执行器表可注入（PC05b 的演示文稿执行器在集成时注册进来，你不要实现它们，测试里遇到演示文稿节点用桩即可）。

调度器职责（§3.7-3，已定）：
- 用 `GraphRules.executionGraph` / `executionEdges`（`keepBlocked: true`，PC01 交接）处理旁路后的执行投影，再拓扑排序；有环时整次运行失败并给出源文案。
- 上游缺失或出错时不调用执行器，直接给错误「已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。」。
- 任一输入 `mock == true` 时把输出 `mock` 置真，并在 notes 追加说明。
- 并发上限可配置，**默认 1**（与网页版串行一致）；大于 1 时只有互不依赖的节点并行。
- 取消（`CancellationToken`）：正在运行的节点收到取消后标记为取消/错误，后续节点不再开始。
- 失败节点定位：汇总里给出失败节点 id 与原因；支持从失败节点重试（只重跑它和下游）。
- 状态与输出通过 `RunObserver` 回调；UI 线程不做重计算（Runner 全部在后台任务里执行）。

### 2. 凭证选择

从 `context.credentials.credential(role:project: context.projectId)` 取工作流 id 与凭证。照 `server/projects.js` 的 `role()` 实现画布统一工作流的回退规则（PC04 交接：旧键 `ALPHA_TOKEN` / `ALPHA_TOKEN_M2` 已按 generate / refine 导入，回退由你实现）。取不到时报错，文案照源（例如未配置凭证的提示），不得伪造结果。

### 3. 九个图像类执行器（`Executors/Image/`）

| 角色 | 节点（`NodeCatalog`） | 源参考 |
|---|---|---|
| generate | `io.m1lab`、`M1` | `server/index.js` `executeGenerate`、`m1Run.js` |
| refine | `io.m2lab`、`M2`、`M2.finish`（终稿强化） | `executeRefine`、`realRun.js` `runM2Live` / `continueRefine`、`shared/refinement.js` |
| creative | `prompt.creative` | `server/creative.js`、`shared/creative.js`、`src/flow/creative.js` |
| style | `io.style` | `server/styles.js`（select 部分）、`src/flow/styles.js` |
| illustration | `io.character` | `server/illustrations.js`（select 部分）、`src/flow/illustrations.js` |
| rationale | `design.rationale` | `server/rationale.js`、`src/flow/rationale.js` |
| fusion | `image.fusion` | `server/fusion.js`、`shared/fusion.js` |
| separation | `image.separate` | `server/separation.js`、`shared/separation.js` |
| vectorize | `image.vectorize` | `server/vectorize.js`、`shared/vectorize.js` |

- 请求的输入字段、上传/下载顺序、结果解析、错误文案**严格照源**，不要猜。上传前的 JPEG 压缩、SVG→PNG 用 PC09 在 `Local/` 的实现。
- 图像引用形状照 §3.3：本地 `{"kind":"local","path":…}`、平台文件 `{"kind":"file","fileId",workflowId,…}`。下载平台文件时从引用里取 `workflowId` 传给 `download`（PC04 交接），缺失时报中文错误。
- 来源追溯：照 `shared/provenance.js` 与 `server/index.js` 的 `resolveProvenance`，输出里带 provenance。
- 平台文件约 24 小时过期：照源（约 498 行）在过期且本地有存档时改用存档文件。

### 4. 历史存档

写入 `context.historyDirectory/<runId>/`，格式与 `server/index.js` 的 `archiveRun`（约 351 行）一致：`runId` 规则（ISO 时间戳去掉 `:` `.` 取 19 位 + `-` + 4 位 base36 随机）、`meta.json` 字段、`cand-N.<ext>` 文件名（`mimeExt` 规则）、refs。另写读取函数，等价于 `historyItemToJson`。目标是新旧互读：网页版写的历史原生端能读，原生端写的网页版能读。

## 验收（全部通过才算完成）

```bash
apps/macos/scripts/test-all.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --build-tests --package-path apps/macos 2>&1 | grep -c "warning:"   # 必须输出 0
```

- 原有 93 项测试不退化，构建零警告。
- 每个执行器至少一个回放测试（成功）与一个失败测试（平台报错或凭证缺失），断言发给平台的输入（`MockAlphaTransport.calls`）与源一致、结果 `mock = true`。
- 调度器测试：拓扑序、旁路、上游缺失报错、mock 传染、并发上限（默认 1 时严格串行）、取消、从失败节点重试、有环报错。
- 模拟试跑：对 5 个模板逐个跑一遍，汇总与逐节点状态、notes 与源一致（可以用 `node` 跑源 `engine.js run` 导出黄金样例放 `tests/fixtures/alpha/image/`，浏览器全局做最小桩并写注释）。
- 整图回放：模板「主视觉生成与精修」「主视觉融合与强化」在回放下真实运行模式跑通。
- 历史互读：读一份按网页版格式手写的历史目录；原生端写出的目录结构与字段和源一致（逐字段断言）。
- 写 `docs/evidence/PC05a/验收.md`：做了什么、如何验证（命令与测试数量）、没验证什么（明确写「未做真实平台调用，原因 D6」）、与源逐项对照表（源函数 → Swift 实现 → 差异）。
- 更新 `docs/STATUS.md` 的 PC05a 行。

## 卫生要求

- 临时文件只放 `apps/macos/.build/pc05a-tmp/`，不写 `/tmp`；测试的历史目录也建在那里或 XCTest 临时目录，结束后删除。
- 不要用 `timeout` 之类的命令包裹测试。如果测试卡住被你中断，必须清理本 worktree 残留的 `xctest` 进程（只杀命令行路径含当前目录的那些）。

## 收尾

- 在当前分支提交，可以分几次。提交信息格式 `PC05a <一句话中文>`，末尾加一行空行和 `Co-Authored-By: pi agent <noreply@local>`。
- 允许在本 worktree 执行 `git add` / `git commit`（会写入主仓库 `.git/worktrees/` 元数据，属于允许范围）。不要推送、不要合并、不要切换分支、不要改 git 配置。
- 最终回复用中文写一份简短报告：完成项、未完成项及原因、需要集成负责人决定的事、验收命令的实际输出摘要。
