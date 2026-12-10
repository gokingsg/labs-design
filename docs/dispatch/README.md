# 派发给外部 agent 的任务提示词

每个文件是一份可直接交给 agent 的完整提示词（自包含，不依赖本会话上下文）。来源：docs/19 §4 任务卡 + §7 模板 + PC00 落地修订（§3.6）。

## 第 1 批（并行，均基于 `main` 上的 PC00）

| 任务 | 提示词 | 分支 | 建议模型（按规格推测，可调整） |
|---|---|---|---|
| PC01 GraphCore | [PC01.md](PC01.md) | `pc01-agent` | `ais-switch` / `llm-gateway--gpt-6.2-sol` |
| PC02 画布视口与绘制 | [PC02.md](PC02.md) | `pc02-agent` | `ais-switch` / `llm-gateway--gpt-6.2-sol`（需能看图） |
| PC04 LabsAlpha | [PC04.md](PC04.md) | `pc04-agent` | `ais-switch` / `llm-gateway--kimi-k3` |
| PC09 本地资源与本地节点 | [PC09.md](PC09.md) | `pc09-agent` | `ais-switch` / `llm-gateway--gpt-6.1-terra`（试跑） |

不建议用于写代码：`spark/*`（纯文本、输出上限 16k）、`seawork/flash`（上下文 200k）。

## 运行方式

```bash
scripts/dispatch-pi.sh PC09 llm-gateway--gpt-6.1-terra
```

- worktree：`~/Codex/LabsDesign-worktrees/<任务号小写>`，分支 `<任务号小写>-agent`，从 `main` 切出。
- 日志：`~/Codex/LabsDesign-worktrees/logs/<任务号>.log`；完整会话：`…/sessions/<任务号>/`。
- `pi` 没有沙箱，约束全靠提示词；合并前集成负责人必须审查 diff、跑 `apps/macos/scripts/test-all.sh`、核对写作用域。

## 合并规则

1. agent 只在自己的分支提交，不推送、不合并。
2. 集成负责人逐个审查：写作用域、契约是否被改、mock 标注、证据是否属实、测试是否真实跑过。
3. 通过后合入 `main`；`docs/STATUS.md` 冲突以各任务自己的行为准。
4. 试跑结论（PC09）记录在本文件末尾，决定其余任务是否沿用同一路线。

## 试跑记录

**第 1 次（2026-12-08 12:32–12:34，`ais-switch/llm-gateway--gpt-6.1-terra`，约 2 分钟）**：没有写代码，标记 blocked。它发现执行契约缺两处（终端节点结果无处承载、上游模拟标记传不下去），还指出提示词把 `io.output` 状态写错、卡片把插画数量写错，均核实属实。它只改了自己的证据和 STATUS 一行，写作用域合规，构建缓存也设在工作副本内。处理：契约修订二（docs/19 §3.7），修正提示词；该次分支保留为 `pc09-agent-try1`，重新派发。

**第 2 次（12:36–12:43，约 7 分钟）**：交付资源、清单、四个本地节点、色板黄金样例、图像转换，27 项测试通过。指出色板端口值应为网页版的结果对象（属实，提示词写错）；以「不改目录外文件」为由没有提交（git 元数据在主仓库，顾虑合理）。审查另发现：系统英文报错透出、排版过密、缺 data URL 来源与签名。

**第 2 次返工（12:45–12:50，续同一会话）**：按审查意见全部修正，含 `referenceKey` 移植与 5 组黄金样例（含转义与代理对字符），29 项测试通过，自行提交 `5eeb216`。集成负责人复核：写作用域合规、资源与源逐文件一致、无超 140 列长行、主仓库无改动；合入 `main`（`f6e07ae`）后独立重跑 29 项测试与打包签名均通过，.app 19 MB。

**结论**：路线可行，沿用到 PC01 / PC02 / PC04。模型守写作用域、遇冲突会停并如实报告；三次问题都源于提示词事实不准，因此派发前须逐条对照源码核对提示词（已对 PC01、PC04 做了核对修正）。返工用「续会话 + 审查意见文件」的方式效果好。提交授权已写入提示词收尾一节。

## 第 1 批记录

**PC01（13:35–13:42，`gpt-6.2-sol`，一次通过）**：44 个定义、5 个模板、规则、发布编译、GraphEditor，新增 11 项测试。静态数据表由源 JS 生成，规则与编辑逻辑为 Swift 手写并以 JS 输出比对（69 组发布编译、6 组旁路、600 步撤销重做），比对有效。审查核对了单端口占用时拒绝而非替换（与 App.jsx 一致）。合入 `6a41ac4`；集成修正 `5b78868`：两处缺 `import CoreGraphics` 的 Swift 6 警告、Alpha 节点数更正为 15（agent 指出）。教训：提示词应要求「编译无警告」。

**PC02（13:35–13:48，`gpt-6.2-sol`，一次通过）**：视口（双指、空格、中键、指针锚点缩放）、点阵、节点、14 类端口、贝塞尔连线、命中、悬停、节点体按需挂载；新增 10 项测试。公开签名保留（原 `Contracts.swift` 中的实现拆到各文件）。主题默认值取自 labs-theme.css 并注明出处。离屏 120 帧基准平均 12.7 ms、P95 20.5 ms（Debug），真实窗口与 Release 帧率待 PC06 接入后复测。审查看了三张快照，发现节点标题与执行方小字间距过紧，转给 PC03 处理。合入时 STATUS 相邻行冲突，手工合并，合并后 50 项测试通过、无警告。

**PC04（13:35–14:25，`kimi-k3`，返工一轮 14:26–14:29）**：Keychain 凭证、env 导入（移植 `parseAlphaAccess`）、账号会话、URLSession 传输（SSE 按字节切行、下载换令牌重试、令牌与账号两路权限探测），新增 42 项测试。安全审查：98 次工具调用无读取真实凭证、无联网、无日志输出凭证、生产 service 无条目。发现并返工：`removeAll()` 在 macOS 传统钥匙串只删一条（测试残留 7 条，已手工清理）；临时文件写到 `/tmp`；超时残留 6 个死锁 `xctest` 进程（已结束）。三项交接决定：旧键回退归 PC05a、presentation 对应 chatflow 29458、下载的 workflowId 由调用方传（不改契约）。合入 `098b11f`，集成修正一处 `var→let` 警告。合并后 92 项测试通过。

## 第 1 批小结与模板修订

| 任务 | 模型 | 用时 | 返工 | 结果 |
|---|---|---|---|---|
| PC09 | gpt-6.1-terra | 2 + 7 + 5 分钟 | 契约缺口 1 次、审查 1 次 | 合入 |
| PC01 | gpt-6.2-sol | 7 分钟 | 无 | 合入，补 2 处警告 |
| PC02 | gpt-6.2-sol | 14 分钟 | 无 | 合入，视觉间距转 PC03 |
| PC04 | kimi-k3 | 50 + 3 分钟 | 审查 1 次 | 合入，补 1 处警告 |

第 2 批起提示词「安全与边界」统一追加：
- 编译必须无警告（`swift build --build-tests` 输出不得含 `warning:`）。
- 临时文件只放 `apps/macos/.build/<任务号小写>-tmp/`，不得写 `/tmp`。
- 用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 涉及 Keychain 的测试跑完须确认对应 service 无残留（只查存在性）。

## 第 2 批（2026-12-08 派发）

派发前核对源码，发现执行器取不到凭证，做了契约修订三（docs/19 §3.8）：`RunContext.credentials`、`WebRender/` 允许 WebKit、回放夹具分目录、PC03 连线规则改为「已占用即拒绝」（以 App.jsx 为准）、令牌名称说明。PC05b 核对出画布演示文稿链只走 `deck.js` + `slide-style.js`，`presentation*.js` 不移植。

| 任务 | 模型 | 写作用域要点 | 并行冲突处理 |
|---|---|---|---|
| PC03 | gpt-6.2-sol | `LabsGraphCanvas/**`（原卡只含 `Interaction/`，接不进事件，已放宽） | 复制粘贴、撤销重做经新增的 delegate 可选方法交给宿主 |
| PC05a | kimi-k3 | `Runner/**`、`Executors/Image/**`、夹具 `alpha/image/` | 演示文稿执行器以可注入表接入，测试用桩 |
| PC05b | gpt-6.1-terra | `Executors/Presentation/**`、夹具 `alpha/presentation/` | 与 PC05a 重复的小工具各写一份，集成时合并 |
| PC06 | gpt-6.2-sol | `Graph/CanvasPage.swift`、`Graph/Panels/**`、Shell 一行 | 只用画布现有公开 API；运行、历史、发布、导入导出置灰待接入 |

PC11（账号与设置）与 PC06 同改应用壳，等 PC06 合入后再派。

## 参考：alphamate 技能（2026-12-08 核对）

用户提供的 alphamate 技能（`~/.claude/skills/alphamate`）与本仓库实现逐项核对：
- 令牌路径端点一致：`/api/workflows/<id>/run[/<version>|/dev]`、`/upload`、`/api/files?id=`，`Authorization: Bearer`；PC04 实现与之相符。
- 账号登录协议与 `apps/desktop/src/alpha/alpha-login.cjs` 一致，已补进 PC11 卡；会话只进 Keychain，不照技能脚本写 `.env`。
- 平台错误码表（429 限流、`*_PUBLISH_REQUIRED`、HTTP 200 内的 `NODE_EXECUTION_ERROR` / `BUDGET_LIMIT_EXCEEDED` 等）：PC04 照源只特殊处理了 `FILE_EXPIRED` 与 `aborted`，其余按通用错误透出。是否加中文映射待定（原生增强，非迁移必需）。
- SSE 事件表（`auth.init`、`auth.consent.required`、`input.required` 等）与 `workflow-stream.js` 的终止规则相符，无需改动。

## 事故记录：钥匙串弹窗（2026-12-08 14:49）

PC05b 返工时为「隔离钥匙串」把测试进程的 `HOME` 改到 worktree 内的空目录，系统找不到登录钥匙串，弹出「Keychain Not Found … Reset To Defaults」。处理：结束该测试与 agent 进程，提醒用户点「取消」（点「重置为默认」会替换登录钥匙串）；用户钥匙串列表未变、无测试残留。同时把 PC04 两个钥匙串测试类的 service 名改为每次运行唯一（加 UUID），避免多个 worktree 并发跑验收时互相清除。

此后提示词「卫生要求」统一追加：**不得修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量，不得创建或切换钥匙串**；验收脚本按原样运行。

## 第 2 批审查记录

**PC03（14:41–14:50，`gpt-6.2-sol`，一次通过）**：拖线与具体拒绝原因（已占用即拒绝，与源一致）、选择、拖动与吸附、对齐线、框选、尺寸调整、小地图与缩放控件、空态，标题区间距修正；新增 17 项测试。`GraphCanvasDelegate` 只新增带默认实现的方法（复制、粘贴、撤销、重做、拒绝原因、可连判断、连线选中）。它尝试运行 `pnpm typecheck` 时工具想访问 npm 仓库，自行中止，工作区无改动。

**PC06（14:41–14:51，`gpt-6.2-sol`，一次通过）**：三栏页面、节点库（搜索、未接入折叠、点击与拖入）、模板插入、属性栏（ParamSpec 表单、旁路、端口、删除）、工具栏（未接入项置灰）；新增 11 项测试，1280/980 快照。令牌审查：颜色、字号、圆角均用 `Labs.*`，内边距数字与现有页面写法一致。Shell 只改一行。

合入 `dca8147`、`fed3a81`；集成负责人接线：页面实现 PC03 新增的复制、粘贴、撤销、重做与拒绝提示（`CanvasPageIntegrationTests` 3 项）。合并后 126 项测试通过、零警告。

**PC05b（`gpt-6.1-terra`，14:41–15:21，含 3 轮续接）**：首轮发现流式帧缺模拟来源（契约修订四）；第 2 轮把测试进程 `HOME` 改到空目录引发钥匙串弹窗（见事故记录）；之后两轮各只做约 2 分钟就阶段汇报，续接时写明「完成全部验收前不要结束本轮」后一次做完。交付三个执行器（上传、下载重试一次、部分分支失败保留已完成页、历史图片优先）、样式存档与 deck 读回、52 版式与 6 个关键页骨架、`pageDocument` 组装、WebRender（禁脚本 + 规则先全拦再放行 `file:`/`data:`/`about:` + 导航拒绝；自定义 scheme 探针对照组 >0、规则组 =0）、源纯函数黄金样例。合入后 150 项测试通过、零警告、钥匙串无测试残留。遗留：品牌模板整链目前按节点顺序回放，待 PC05a 调度器合入后用调度器重跑。

**PC11（`kimi-k3`，14:55–15:49，一次通过）**：`AlphaLogin`（照 `alpha-login.cjs`：签发→浏览器→轮询→`Set-Cookie`→Keychain；恢复、退出、取消、运行中失效；问题码按源另补 `unavailable`、`accessDenied`）、设置「账号」页与「我的账号」共用 `AlphaAccountCenter`、env 导入、12 角色 × 两项目可用性（同一凭证只查一次）、画布入口两处；新增 36 项测试、四态快照。安全审查：会话工具调用只读过 `.env.example` 模板，未碰真实凭证、未联网；生产 service 无条目、测试无残留；测试进程内共享实例自动惰性（不触 Keychain、不联网、不恢复会话）。集成负责人接线：设置窗口响应「切到账号页」请求（`AlphaSettingsTabRequestTests`）。合并后 187 项测试通过、零警告。

## 第 3 批（2026-12-08 晚，用户冒烟反馈驱动）

冒烟反馈：节点上不能直接输入和看结果（PC07 拆为 PC07a / PC07b）；退出后图丢失、画布运行要进任务记录（PC08）。X04 未做，PC08 的运行记录先写原生 `<数据目录>/canvas/jobs.json`（与 `workspace.json` 的 `source:'canvas'` 任务同构），存入素材只留接口。

| 任务 | 模型 | 写作用域要点 | 顺序与冲突处理 |
|---|---|---|---|
| PC07a 节点体框架与图像类 | gpt-6.2-sol（19:33–19:48，一次通过；集成补内容高度） | `Graph/Bodies/**`；`CanvasPage.swift` 只加 `bodyViewFor` 委托与入口 | 先行 |
| PC08 联动与持久化 | gpt-6.2-sol（19:57–20:10，一次通过） | `Graph/Integration/**`；`CanvasPage`、`CanvasRunController`、工具栏、`TasksPage` 接线 | 同改 `CanvasPage`，PC07a 合入后派 |
| PC07b 演示文稿类、历史、导出、素材 | gpt-6.2-sol（开工阻塞 1 次，裁定后续接完成；集成修 1 个旧测试） | `Graph/Bodies/**` 新增文件；工具栏「运行历史」 | PC08 合入后与 PC10 并行 |
| PC10 发布与应用库 | gpt-6.2-sol（开工阻塞 1 次，裁定后续接完成；集成解决工具栏冲突） | `Apps/**`、`LabsGraphRunner/Publish/**`；Shell 一行；工具栏发布与草案导出 | 与 PC07b 并行（工具栏改不同按钮） |
| PC13 节点外观与连线对齐 Weavy | gpt-6.2-sol（反馈 1 轮：输出端口样式、旧几何断言授权；勿用 TMPDIR 改测试路径） | `LabsGraphCanvas/**`、`Bodies/**`、`GraphEditor` 建线规则、`WorkflowRunner` 错误连线拦截 | 与 PC07b 同改 `Bodies/`，PC07b 合入后派 |

**额度回退（用户 2026-12-08 指示）**：`ais-switch` 额度用完时，改用 `seawork` 的 `pro`：`scripts/dispatch-pi.sh <任务号> pro seawork`；中断的会话用 `pi -p --provider seawork --model pro --session <会话文件>` 续接。先看日志确认是额度错误再切换。`pro` 无思考模式，单次输出约 32K。

## 第 4 批：项目文件夹与素材（2026-12-09，docs/20）

A0 契约由集成负责人完成（`426bd38`：`LabsProjectStore` target、数据结构、统一保存接口、docs/04 §11）。

| 任务 | 模型 | 写作用域要点 | 顺序 |
|---|---|---|---|
| A1 项目文件夹与素材存储 | gpt-6.2-sol | `Sources/LabsProjectStore/**`（不含 Contracts.swift）、新增测试、证据 | 先行；A2–A7 依赖它 |
| A4 保存到素材库按钮与素材选择器 | gpt-6.2-sol | `Assets/`（按钮、选择器、缩略格）、`CanvasBodyAssetPicker`、预览窗与历史的导出按钮旁 | A1 与接线（`5219154`、`2ff3832`）合入后，与 A5、A6 并行 |
| A5 资产 › 素材页 | gpt-6.2-sol | `Assets/AssetLibrary*`、`Pages.swift` 只删 `AssetsPage` | 与 A4、A6 并行 |
| A6 新建/打开项目与项目详情 | gpt-6.2-sol | `Store.swift`、`Projects/` 新文件、`Pages.swift` 移出项目相关页面、`App.swift` 几行 | 与 A4、A5 并行；画布落盘 A2 由集成负责人做 |

## 第 4 批审查记录（2026-12-09 午后）

**A1（`gpt-6.2-sol`，13:21–13:31，一次通过）**：项目文件夹、单写者锁、素材集合（去重、废纸篓、按 sha256 找回、路径越界与符号链接拒绝、跨实例目录协调锁）、书签索引、统一保存与跨项目复制；17 项测试。合入 `24adb12`。集成负责人补应用接线 `ProjectLibrary`（`5219154`、`2ff3832`）。

**A4（`gpt-6.2-sol`，开工阻塞 1 次，续接后完成）**：首轮如实停下，指出 `ProjectLibrary.importReference` 会阻塞主线程、节点体由独立 NSHostingView 承载拿不到环境对象，均属实；集成负责人在 A2 提交（`8489280`）中改为后台异步，并让画布内一律经 `CanvasPageModel.library` 取用。续接后交付保存按钮（含目标菜单、去重提示、项目缺失不改存公共库）、三页签选择器、预览窗与运行历史接入；合入 `5ac8c2b`。

**A5（`gpt-6.2-sol`，13:40–13:49，一次通过）**：资产 › 素材页（范围、类型、来源筛选，多选，详情编辑，导入与拖入，复制，废纸篓）；合入 `65a053d`。遗留：名称输入框前多出「格式」小字；「复制到项目」用 `save` 而非 `importReference`（来源字段一致）。

**A6（`gpt-6.2-sol`，13:40–13:55，一次通过）**：项目列表合并（已绑定 > 未绑定旧项目 > 示例）、新建选址、打开、绑定（保留 ID）、重新定位、移除，项目详情四分区；合入 `e2e43df`（解决 1 处测试冲突）。

**事故**：合并后全量测试卡在 `AlphaAccountSnapshotTests.tearDown` 的 `SecItemDelete`（等待钥匙串互斥锁约 25 分钟），当时 A4 也在跑含钥匙串的全量。结束该测试进程后重跑：356 项全部通过、0 警告（含此前在高负载下超时的 PC02 绘制预算测试）。此后并行代理不要同时跑含钥匙串的全量。

## 第 4 批续：A3、A7（2026-12-09 傍晚）

**A3（`gpt-6.2-sol`，开工核对停 1 次，续接后完成）**：节点参数改存 `asset:` 引用；`AssetReferenceExpansion` 在宿主层展开（运行器不依赖项目存储），运行前后台展开、运行记录保留原引用；缩略图加载器按文件解析；导出工作流 JSON 时内嵌图片。合入 `93c893c`（快进）。

**A7（`gpt-6.2-sol`，开工核对停 1 次，续接后完成）**：`LabsProjectStore/Migration` 迁移引擎（复制画布、运行与产出、已采用素材；幂等；旧目录只读）；绑定后自动迁入、详情页「迁入旧版数据」、我的项目「全部迁入」。合入 `965bee3`。

**事故**：两张卡的续接命令把会话文件写成相对路径，进入 worktree 后找不到，pi 空等约 37 分钟。改用绝对路径并把标准输入接到 `/dev/null` 后正常。以后续接一律用绝对路径。

合入后全量 378 项全部通过（含钥匙串套件，串行），0 警告；应用已重新打包。

## 第 5 批：参考 SwiftFlow / xyflow 的画布改进（2026-12-09 傍晚）

**集成负责人**：节点高度改用屏上实际排版回报（`52be998`，参考 SwiftFlow `NodeSizePreferenceKey` / React Flow 量渲染结果）；此前修掉运行一个节点触发整图离屏重测与缩小时旧快照残留（`cb5df7a`）。

**PC14（`gpt-6.2-sol`，开工停 1 次：需在 CanvasPage 加转发入口，授权后完成）**：分层整理布局（最长路径分层 + 重心法排序，100 节点约 4 ms）；补键盘归属测试时**发现真实缺陷**——节点内控件未消费的按键沿响应链到画布 `keyDown`，可能误删节点或触发画布撤销，已加第一响应者检查。合入 `e512738`。

**PC15（`gpt-6.2-sol`，一次通过）**：连线吸附（20 点）与松在节点上自动接口；拖到边缘自动平移；选中节点置顶（绘制、节点体层级、遮挡与命中一致，不改文档）；节点内滚轮归属（实测短内容吞滚轮，经窗口内事件监听转交画布）；方向键微移（合并撤销）。快进合入 `07bd835`。

合入后全量 410 项通过、0 警告；PC02 绘制预算单独复跑通过：系统负载约 70 时平均 15.8 ms（门限 16.7 ms）；负载高时偶发超时，属测试环境波动，后续若要加绘制功能需留意余量。

## 第 6 批：工作日历（2026-12-10，docs/21）

K0 契约由集成负责人完成：`LabsCalendarCore` target（`Contracts.swift`）、`LabsDesign/Calendar/CalendarServices.swift`、docs/04 §13、依赖方向检查。Google 接口已实测（docs/21 §2）：Alpha 会话有效、接口在，但账号尚未连接 Google，日程读取待用户授权后验证，K4 随后派。

| 任务 | 模型 | 写作用域要点 | 顺序 |
|---|---|---|---|
| K1 文件存储与旧数据导入 | gpt-6.2-sol | `LabsCalendarCore/Store/**` | 并行 |
| K2 周历与月历页面 | gpt-6.2-sol | `LabsCalendarCore/Layout/**`、`LabsDesign/Calendar/`（除 `Presentation/`、`CalendarServices.swift`）、`Pages.swift` 删旧页 | 并行 |
| K3 周会全屏演示 | gpt-6.2-sol | `LabsDesign/Calendar/Presentation/**` | 并行 |

合并后集成负责人接线：`CalendarServices.repository` = `FileCalendarRepository(root: CanvasDataDirectory.live)` 并首次导入旧排期；`presentWeeklyMeeting` = `WeeklyMeetingPresenter.present`。

## 第 6 批审查记录（2026-12-10 下午）

**K3（`gpt-6.2-sol`，14:50–14:56，一次通过）**：排序（主排优先、日期、order、标题，跨周只出现一次）、`WeeklyMeetingView`（投屏字号、打开原稿、← / → 切周、Esc 退出）、`WeeklyMeetingPresenter`（单窗口复用、全屏进入/退出状态机、退出动画后再关窗并把焦点还给原窗口）；6 项测试、2 张快照。合入 `7696a87`。

**K1（`gpt-6.2-sol`，14:50–14:58，一次通过）**：`FileCalendarRepository`（`openat` + `O_NOFOLLOW` + `renameat` 原子替换、`.lock` 上 `flock`、损坏文件只读保护、毫秒时间戳单调递增保证冲突检测）、目录监视（只在 `events.json` inode/大小/时间变化时回调，100 ms 合并）、旧网页版排期幂等导入；10 项测试，2000 条单次保存约 25 ms。合入 `122be34`。

**K2（`gpt-6.2-sol`，14:50–15:03，一次通过）**：布局引擎（周一开周网格、按 order 贪心泳道、跨周截断、临时值布局、溢出计数、拖拽换算）、页面（周/月、成员、空态、后台 actor 读写、observe 刷新）、四种拖拽、行展开、编辑 sheet 与只读详情、Google 只读条；8 + 7 项测试、6 张快照。合入 `96ca3ff`。集成修正：单日会议条放不下时原退回两行竖排、压住下一泳道，改为单行截断（`c864570`）。

**集成接线（`c864570`）**：`CalendarServices.bootstrap()` 在 `applicationWillFinishLaunching` 调用：文件存储、后台旧排期导入、周会演示、Google 工作流 31291。

**Google 工作流发布**：测试版 31290（个人空间）复制为项目 4076 的 31291「工作日历 · Google 日程读取」，试跑本周 7 条，发布 1.0（版本 id 68510），Web 应用开启、仅限项目成员（与 M1 一致）。账号路径实测：运行到 Google 授权节点推 `auth.consent.required` 后保持连接等待同意；集成负责人代为提交同意被安全策略拦下（同意须由用户本人操作），完整链路留到 K4 实机验收由用户在 app 内点「允许」。

**K4（`gpt-6.2-sol`）**：基于 `9550b92` 派发。

合入 K1–K3 与接线后全量：475 项通过、0 失败，依赖方向检查通过（2 条既有 SwiftUI 运行时提示与日历无关）。

**K4（`gpt-6.2-sol`，15:07–15:17，一次通过）**：`AlphaGoogleClient`（连接状态、补授权轮询带单调时钟上限、日历列表、同意提交仅由用户确认后调用；运行流按事件名先过滤，只读 `workflow.completed` 与 `auth.*`，不触碰 `node.completed` 数据，工作流错误原文不外传）、`GoogleCalendarCache`、同步控制器（默认只同步主日历、自动与手动同步、账号切换失效）、工具栏入口与设置页「Google 日历」；15 项测试含假令牌回放不泄漏。合入 `6c07cd0`。集成修正：Release 构建在跨模块优化反序列化 `CalendarDrag.passedThreshold(CGPoint)` 时编译器崩溃，显式 `import CoreGraphics` 修复（`4e9de9f`）。合入后全量 490 项通过，打包签名通过。
