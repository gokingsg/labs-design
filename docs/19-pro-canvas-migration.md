# 19 · 专业画布原生迁移计划（多 agent 并行）

> 2026-12-08 起草，待负责人确认 §2 的决策后开工。取代 docs/15 中 X12–X14 的粗粒度任务卡，并补齐应用库（原 Studio）与本地资源部分。
> 目标读者：领取任务的 agent（Claude、Codex 等）与负责人。每张任务卡可独立交付；开工前按 AGENTS.md 读完必读文档，再读本文 §1、§3、§4 和自己的任务卡。

## 0. 目标与边界

**完整迁移**指：网页版「设计 → 专业工作台」（T37–T39，`apps/node-canvas/`）现有的全部能力，在原生应用中以纯 Swift 实现，行为与网页版一致：

| 范围 | 内容 |
|---|---|
| 编辑 | 视口平移缩放、节点增删移动缩放、类型化连线、框选多选、复制粘贴、撤销重做、旁路（bypass）、小地图、适应窗口 |
| 节点 | registry.js 中全部节点定义；15 类 Alpha 执行节点 + 4 类本地节点可真实运行（PC01 按源码核实为 15，原写 14）；概念模块（M3–M9、G/V/K/E 原子）与网页版一样列在「未接入」中，不可运行 |
| 执行 | 拓扑序整图运行、单节点运行、旁路虚拟连线、失败定位与重试、运行历史与恢复 |
| 联动 | 草稿按 Labs 项目保存；输入节点从项目素材选图；结果存入项目素材；真实执行登记到任务记录；工作流模板一键插入 |
| 发布 | 画布编译为应用版本，应用库（原 Studio）按项目运行已发布版本；Alpha 发布准备 |

**不做**：新增节点能力；改变节点语义或端口；在应用内运行 Node/Electron；用 WKWebView 承载编辑界面（WKWebView 只用于显示生成的演示 HTML 与图片预览，见 AGENTS.md SwiftUI 附加规则 3）。

**网页版是回归基准**：任何行为争议以 `apps/node-canvas/` 源码和运行中的网页版为准。

## 1. 现状盘点（迁移依据）

| 源（只读参考） | 规模 | 职责 | 迁到 |
|---|---|---|---|
| `src/flow/registry.js`、`vendor/sea-capability-data.js` | 690 行 | 节点定义、端口类型、兼容规则、执行方 | PC01 |
| `src/flow/engine.js`、`bypass.js`、`nodeFactory.js` | 420 行 | 拓扑排序、成环检测、旁路虚拟连线、节点默认尺寸 | PC01 |
| `server/workflows.js` | 231 行 | 发布前编译校验（1–30 节点、可发布节点白名单）、版本、运行任务 | PC01（校验）/ PC10（版本与运行） |
| `src/App.jsx` 画布部分、React Flow | 585 行 | 编辑交互、持久化、模板插入 | PC02 / PC03 / PC08 |
| `src/components/*` | 26 个组件 | 节点库、属性栏、各类节点体、灯箱、素材选择、历史、发布对话框 | PC06 / PC07 |
| `server/alpha-session.js`、`workflow-stream.js`、`index.js` 中 alphaFetch | ~400 行 | Alpha 账号会话、访问校验、工作流运行、上传、文件下载、流式结果 | PC04 |
| `server/index.js` 各 execute* 与 `creative/fusion/separation/vectorize/rationale/styles/illustrations.js` | ~1,500 行 | 图像类节点执行与历史存档 | PC05a |
| `server/slide-style.js`、`deck.js`、`presentation*.js`、`shared/deck-layouts.json` 等 | ~1,100 行 + 约 2 MB JSON | PPT 样式与整套演示 | PC05b |
| `server/illustrations/`（4.3 MB）、`server/styles/`（9.2 MB）、`shared/design-md/` | 素材与清单 | 插画元素库、风格库、设计规范 | PC09 |
| `src/Studio.jsx`、`src/studio/*` | 1,540 行 | 应用库：项目、应用列表、运行表单、结果 | PC10 |
| `src/labs-bridge.js`、`labs-templates.js` | 130 行 | Labs 联动与 5 个工作流模板 | PC08 |

**Alpha 执行方映射**（`registry.js` `WORKFLOW_ROLES`）：M1/io.m1lab → generate；M2/io.m2lab/终稿强化 → refine；prompt.creative → creative；io.style → style；io.character → illustration；design.rationale → rationale；融合 → fusion；分离 → separation；转 SVG → vectorize；PPT 样式 → slideStyle / slideStyleAuto；design.presentation → deck。本地：io.brief、io.image、io.output、design.palette。

**原生依赖替换**：`@resvg/resvg-js`（vectorize、pose-composite 的 SVG→PNG）→ 系统 SVG 渲染（`NSImage` / Core Graphics，必要时 WKWebView 离屏快照）；`/usr/bin/sips`（转 JPEG 1600px）→ ImageIO。均不新增第三方依赖。

## 2. 开工前需负责人确认的决策

> 2026-12-08 负责人确认：D0–D6 全部按「建议」列执行。D0 已完成（初始提交 `e36d40c`，分支开发）；D1 已写入 docs/04 §9.1；D6 无账号，执行类任务只用回放夹具验收，不得宣称真实可用。
>
> 2026-12-08 补充（D6）：负责人有 Alpha 账号，同意在第 2 批（PC05a/PC05b/PC11）合入后**由本人在应用里登录**，对一两个节点做真实冒烟测试。前提：集成负责人先把运行器接进画布页（单节点真实运行入口），登录与凭证导入由负责人本人操作，agent 与集成负责人不经手会话或令牌。冒烟结果单独记录在 `docs/evidence/PC12/冒烟.md`，在此之前所有执行类结果仍只按回放标注。

| 编号 | 决策 | 建议 | 影响 |
|---|---|---|---|
| D0 | 版本管理 | **先 `git init` 并提交现状**；每个 agent 在自己的分支或 worktree 上工作，由集成负责人合并。当前目录不是 git 仓库，多人并行无法隔离与回滚。 | 全部 |
| D1 | 画布草稿存储（数据契约，AGENTS §6） | `<数据目录>/canvas/<projectId>.json`，内容与网页版 localStorage `sea-flow-canvas-v2:<项目 id>` 同构，外加 `schemaVersion: 1`。原子写入，保留上一版 `.bak`。 | PC01、PC08；需更新 docs/04 §9 |
| D2 | 网页版旧草稿 | 原生端无法读取浏览器存储。建议：画板提供「导入 JSON」（文件格式与 D1 相同），网页版不再改动；需要时由用户在浏览器控制台导出。若负责人允许，也可给冻结的网页版加一个「导出草稿」按钮。 | PC08 |
| D3 | Alpha 凭证 | 账号会话与各工作流令牌只存 Keychain。设置窗口提供「导入授权配置」读取现有 `node-canvas.env` 一次性写入 Keychain，不保留明文。 | PC04、PC11 |
| D4 | 资源打包 | 插画与风格素材（约 13.5 MB）和演示版式 JSON 作为 SwiftPM 资源随包分发。 | PC09、发布包体积 |
| D5 | 工程结构 | `apps/macos/Package.swift` 拆为多个 target（见 §3），各任务只写自己的 target，降低并行冲突。 | PC00 |
| D6 | 真实运行验收账号 | 需要一个能运行上述 15 类 Alpha 节点所用工作流的 Alpha 账号或令牌。此前授权请求返回 HTTP 403（STATUS「当前阻塞」）。没有账号时，执行类任务只能做到「模拟传输层测试通过」，不得宣称真实可用。 | PC04、PC05a/b、PC12 |

## 3. 目标结构与接口契约（PC00 落地，其余任务以此为准）

```
apps/macos/
  Package.swift                      PC00 独占
  Sources/
    LabsGraphCore/                   PC01  纯 Swift，无 UI、无网络
    LabsAlpha/                       PC04  Alpha 网络与凭证
    LabsGraphRunner/                 PC05a/PC05b/PC09  执行器与本地节点
      Runner/  Executors/Image/  Executors/Presentation/  Local/  Resources/
    LabsGraphCanvas/                 PC02/PC03  AppKit 画布视图
    LabsDesign/                      应用壳；画布页与面板放 Graph/ 子目录
      Graph/Panels/   PC06    Graph/Bodies/  PC07    Graph/Integration/  PC08    Apps/  PC10
  Tests/
    LabsGraphCoreTests/  LabsAlphaTests/  LabsGraphRunnerTests/  LabsGraphCanvasTests/  LabsDesignTests/
tests/fixtures/graph/               PC01 生成的黄金样例（由源 JS 离线导出）
```

依赖方向（只能向下）：`LabsDesign → LabsGraphCanvas → LabsGraphCore`；`LabsDesign → LabsGraphRunner → LabsAlpha, LabsGraphCore`。`LabsGraphCanvas` 不依赖网络与执行；`LabsGraphCore` 不依赖 AppKit。

### 3.1 文档模型（与网页版草稿同构）

```swift
public struct GraphDocument: Codable, Equatable {
    public var schemaVersion: Int            // 新增，网页版没有时视为 1
    public var nodes: [GraphNode]
    public var edges: [GraphEdge]
    public var viewport: Viewport?           // {x, y, zoom}
}
public struct GraphNode: Codable, Equatable, Identifiable {
    public var id: String                    // 形如 m1_lx3k9a2，见 nodeFactory.nextId
    public var type: String                  // React Flow 组件名：sea / lab / refine，原样保留
    public var position: CGPoint
    public var style: NodeStyle?             // {width, height?}
    public var width: Double?; public var height: Double?
    public var data: NodeData                // {defId, params: JSONValue, bypass}
}
public struct GraphEdge: Codable, Equatable, Identifiable {
    public var id: String
    public var source: String; public var sourceHandle: String   // 输出端口名
    public var target: String; public var targetHandle: String   // 输入端口名
}
public enum JSONValue: Codable, Equatable { case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue]) }
```

要求：任意网页版草稿解码再编码后，除 `schemaVersion` 外字段与顺序语义不变（PC01 用黄金样例验证）。运行态（status、output）不入盘。

### 3.2 节点定义与端口

```swift
public enum PortType: String, Codable { case brief, text, image, layers, mask, regions, report, assets, config, file, any, palette, presentation, slideStyle }
public struct PortSpec: Codable, Equatable { public var name: String; public var type: PortType; public var optional: Bool; public var multi: Bool }
public struct NodeDefinition: Equatable {
    public var id: String; public var title: String; public var group: String; public var kind: String
    public var summary: String; public var boundary: String?
    public var inputs: [PortSpec]; public var outputs: [PortSpec]
    public var defaultParams: [String: JSONValue]; public var param: ParamSpec?
    public var executor: Executor           // .alpha(role: String) / .local / .unavailable
    public var defaultWidth: Double          // nodeFactory.defaultWidth
}
public protocol NodeRegistry { func definition(_ id: String) -> NodeDefinition?; var all: [NodeDefinition] { get }; func compatible(_ from: PortType, _ to: PortType) -> Bool }
```

### 3.3 执行

```swift
public struct NodeOutput: Equatable { public var status: RunStatus; public var ports: [String: JSONValue]; public var notes: String?; public var mock: Bool; public var durationMs: Int }
public enum RunStatus: String { case idle, queued, running, done, review, error, skipped }
public protocol NodeExecutor { func run(node: GraphNode, inputs: [String: [JSONValue]], context: RunContext) async throws -> NodeOutput }
public protocol RunObserver: AnyObject { func runner(_ id: String, status: RunStatus); func runner(_ id: String, output: NodeOutput); func runnerLog(_ line: String) }
public struct RunContext { public var projectId: String; public var historyDirectory: URL; public var alpha: AlphaTransport; public var cancellation: CancellationToken }
```

- 图像在端口间以 `{"kind":"file","fileId":..,"workflowId":..,"historyId":..,"file":..}` 或本地 `{"kind":"local","path":..}` 传递，与网页版 `fileRef` 形状一致。
- **mock 规则**：任何没有真实执行的结果 `mock = true` 且 `notes` 写明原因，UI 必须显示「模拟」标识（AGENTS 硬规则 4）。

### 3.4 Alpha 传输

```swift
public protocol AlphaTransport {
    func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult
    func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error>
    func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String   // fileId
    func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String)   // 数据与 MIME
    func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus          // accepted / accountExpired / webAppDisabled / accountDenied / noPublishedVersion / unreachable
}
public enum AlphaCredential { case token(String), account(session: String) }
public protocol CredentialStore { func credential(role: String, project: String) -> (workflowId: String, credential: AlphaCredential)? }
```

PC00 提供 `MockAlphaTransport`（读 `tests/fixtures/alpha/*.json` 回放），执行类任务在没有账号时用它开发与测试。

### 3.5 画布视图

```swift
public final class GraphCanvasView: NSView {
    public var document: GraphDocument          // 由外部持有的编辑模型驱动
    public weak var delegate: GraphCanvasDelegate?
    public var registry: NodeRegistry
    public var runState: [String: RunStatus]
    public func zoomToFit(); public func setZoom(_ value: CGFloat, anchor: CGPoint?)
}
public protocol GraphCanvasDelegate: AnyObject {
    func canvas(_ view: GraphCanvasView, apply command: GraphCommand)      // 所有修改都经命令，便于撤销
    func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>)
    func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView?   // 节点体由 PC07 提供
}
public enum GraphCommand { case addNodes([GraphNode]), removeNodes(Set<String>), moveNodes([String: CGPoint]), resizeNode(String, CGSize), connect(GraphEdge), disconnect(Set<String>), setParams(String, [String: JSONValue]), setBypass(Set<String>, Bool), batch([GraphCommand]) }
```

节点外框、标题、端口、状态角标、连线由 `GraphCanvasView` 用 Core Graphics 绘制；节点体（表单、候选图、预览）是 `bodyViewFor` 返回的 `NSHostingView`，只为可见且缩放 ≥ 50% 的节点挂载，其余显示占位摘要。撤销栈与命令应用在 `LabsGraphCore` 的 `GraphEditor`（PC01）中，画布只发命令。

### 3.6 PC00 落地修订（2026-12-08）

代码以 `apps/macos/Sources/*/Contracts.swift` 为准，以下是相对上文的修订，后续任务按代码执行：

1. **未知字段保留**：`GraphDocument`、`GraphNode`、`NodeStyle`、`NodeData`、`GraphEdge` 增加 `extra: [String: JSONValue]`。网页版把 React Flow 连线对象原样入盘（含 `type: "default"` 等），不保留会在往返时丢字段。`NodeData` 丢弃运行态 `status`/`output`/`unavailable`，`GraphEdge` 丢弃 `selected`。
2. **`sourceHandle` / `targetHandle` 改为 `String?`**：React Flow 允许为空。
3. **`position` 编码为 `{x, y}`**：`CGPoint` 默认 Codable 编码成数组，与网页版不兼容，已改为手写编解码。
4. **依赖补充**：`LabsAlpha → LabsGraphCore`（平台输入输出用 `JSONValue`），方向仍向下。
5. **类型归属**：`RunStatus`、`NodeOutput`、`GraphCommand` 在 `LabsGraphCore`（画布与编辑器都要用）；`RunContext`、`NodeExecutor`、`RunObserver`、`CancellationToken` 在 `LabsGraphRunner`。
6. **Alpha 结果类型**：`AlphaRunResult{status: succeeded/aborted/failed, outputs, elapsedMs, requestId, errorMessage, mock}`；`AlphaStreamEvent{name, data}`，`terminalResult` 的终止规则照搬 `workflow-stream.js`。`AlphaRunResult.mock` 由传输层决定，回放一律为 true，执行器必须把它传到 `NodeOutput.mock`。
7. **画布代理新增** `canvas(_:viewportChanged:)`（视口不进撤销栈但要写回草稿）；`selectionChanged`、`bodyViewFor`、`viewportChanged` 有空默认实现。
8. **画布配色注入**：`LabsGraphCanvas` 不能引用应用壳里的 `LabsTokens`，新增 `GraphCanvasTheme`，默认只用系统语义色，由 LabsDesign 在 PC06 按令牌注入。PC02 新增的颜色、尺寸都放进这个结构，不在绘制代码里硬编码。
9. **缩放范围** 0.25–2、适应视窗边距 10%，与网页版 ReactFlow 一致。
10. **未接入节点**：`UnavailableExecutor` 返回 `skipped`、无端口数据、`mock = false`、`notes` 写原因（没有伪造结果，所以不算模拟）。
11. **回放夹具格式** 见 `tests/fixtures/alpha/README.md`。

### 3.7 契约修订二（2026-12-08，PC09 试跑发现）

PC09 的 agent 在动手前发现两处契约缺口并按规则停下（证据见分支 `pc09-agent` 首次提交）。修订如下，代码已改：

1. **`NodeOutput.result` / `resultType`**：对应网页版执行信封 `data: {portType, value}`。`io.output` 没有输出端口，结果只能放这里；其它节点通常等于主输出端口值。
2. **执行器输入改为 `[String: [PortInput]]`**：`PortInput{value, sourceNode, sourcePort, mock}`。
3. **职责划分**：执行器只报告自身是否真实执行；调度器（PC05a）负责上游缺失或出错时直接给错误（文案同 engine.js「已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。」），以及任一输入为模拟时把输出标为模拟并在 notes 说明。
4. **`io.output` 本地执行状态为 `done`**，notes「最终结果(来源:<上游节点 id>)。」，与 engine.js 一致；`review` 只出现在真实生成结果直达输出的路径（PC05a）。
5. **`io.brief` 读 `params.value`**：网页版界面（Inspector、SeaNode）写的是 `value`，registry 的 `param.key: 'text'` 只是区分用的标签，不是存储键。
6. **依赖检查放宽**：`LabsGraphRunner/Local/` 可以 `import AppKit`（NSImage 读取 SVG），Runner 其余目录仍禁止。
7. **`RunContext.projectId` 指 Alpha 项目**（4076 / 4336，网页版 `selectedProject()`），不是 Labs 项目 id。色板签名、凭证选择都用它；Labs 项目 id 如需使用，由 PC05a 另加字段并提修订。
8. **`AlphaAccessStatus` 增加 `missing`、`denied`**：令牌路径的检查结果（index.js `checkAlphaToken`），与账号路径的 `accountDenied` 区分。

### 3.8 契约修订三（2026-12-08，第 2 批派发前）

派发 PC05a/PC05b 前核对发现执行器取不到凭证，另有几处与并行写作用域相关的约定。代码已改：

1. **`RunContext.credentials: CredentialStore`**：执行器按 `credentials.credential(role:project: context.projectId)` 取工作流 id 与凭证；真实运行注入 `KeychainCredentialStore`（PC04），测试注入 `InMemoryCredentialStore`。取不到时报错，不得伪造结果。`init` 增加的参数带默认值，已有调用不受影响。
2. **依赖检查**：`LabsGraphRunner/Executors/Presentation/WebRender/` 允许 `import AppKit` 与 `import WebKit`（WKWebView 离屏快照）；Runner 其它目录禁止 WebKit，AppKit 仍只允许 `Local/` 与 `WebRender/`。
3. **回放夹具分目录**：PC05a 的夹具放 `tests/fixtures/alpha/image/`，PC05b 放 `tests/fixtures/alpha/presentation/`，用 `MockAlphaTransport(directory:)` 分别加载，避免并行任务互相覆盖；根目录两份 PC00 夹具不动。
4. **连线规则以源为准**（PC03 卡修正）：网页版 `isValidConnection`（App.jsx 约 168 行）对非 `multi` 的输入口，已有连线时**拒绝**新连线并提示「无法连接:类型不匹配 / 输入口已占用 / 会形成环。」（i18n `toast.cantConnect`）；PC01 的 `GraphEditor.connect` 同样拒绝。原卡「单输入端口替换旧线」与源冲突，改为拒绝并给出具体原因。
5. **令牌名称**：原生端设计令牌是 `DesignSystem.swift` 里的 `Labs` 枚举与 `Labs*` 组件（`LabsButton`、`LabsPanel`、`LabsToolbar`、`LabsTextField` 等），文档里写的「LabsTokens/LabsUI」即指它们。

### 3.9 契约修订四（2026-12-08，PC05b 发现）

PC05b 开工两分钟按规则停下：源 `alphaStreamRun` 要消费 `node.debug` 中间帧（`slide-style.js` 的 `slotOutputs` 在结束输出缺失时靠它保住已完成的风格方向），但流式帧不带来源，执行器无法正确标注模拟。修订如下，代码已改：

1. **`AlphaStreamEvent.mock`**：由传输层填写；`MockAlphaTransport` 的每一帧为真，真实传输为假（`init` 参数默认 `false`）。新增 `terminalResult(requestId:)`，取本帧标记。
2. **`AlphaTransport.producesMockResults`**：协议要求，扩展默认 `false`，`MockAlphaTransport` 为 `true`；供只上传下载、不经运行结果的路径标注 `mock`。
3. **测试与 Keychain**：`test-all.sh` 中 PC04 的 Keychain 测试使用独立的测试 service 并自行清理，各 agent 运行验收脚本属于允许范围，不算「改动目录外文件」。
4. **WebRender 拦截的验证方法**：导航代理看不到图片、脚本、样式等子资源，不能用它计数。改为：`WKContentRuleList`（先 `url-filter: ".*"` 阻止，再对 `^(file|data|about):` 用 `ignore-previous-rules` 放行）加禁用 JavaScript 加导航策略拒绝非本地跳转；测试用一个自定义 scheme 的 `WKURLSchemeHandler` 当探针，页面引用该 scheme 的图片、脚本、样式，装了规则时探针收到 0 次请求，不装规则的对照组收到请求，以此证明子资源被拦截。

## 4. 任务卡

通用要求（每张卡都适用）：遵守 AGENTS.md（中文文案、无 emoji、mock 标注、只用 LabsTokens/LabsUI、不加依赖、不碰源项目与 SpaceDesign）；只写本卡 `write:` 范围；改契约（§3）须先在本文提修订并通知集成负责人；交付时在 `docs/evidence/<任务号>/验收.md` 写清做了什么、怎么验证、没验证什么，并更新 `docs/STATUS.md`。

### PC00 · 工程骨架与契约（串行，先做）
- write: `apps/macos/Package.swift`、各新 target 的 `Contracts.swift` 与空目录、`tests/fixtures/alpha/`、本文 §3 修订
- 依赖: D0、D1、D5 确认
- 内容: 拆 SwiftPM target；把 §3 的类型与协议写成可编译代码（不得用 `fatalError` 占位，用最小可运行的默认实现）；`MockAlphaTransport`；每个 target 一个占位测试；CI 脚本 `scripts/test-all.sh`。
- 验收: `swift build`、`swift test` 通过；现有 8 项测试不退化；应用照常启动。
- 估时: 1–2 天

### PC01 · GraphCore：模型、注册表、规则与编辑命令
- write: `Sources/LabsGraphCore/**`、`Tests/LabsGraphCoreTests/**`、`tests/fixtures/graph/**`（含导出脚本 `export-graph-fixtures.mjs`，只读调用源 JS，离线生成样例）
- 依赖: PC00
- 参考: `registry.js`、`vendor/sea-capability-data.js`、`engine.js`（topoSort / wouldCycle）、`bypass.js`、`nodeFactory.js`、`server/workflows.js`（compileGraph）、`labs-templates.js`、`i18n.js` 中文标题
- 内容: 全部节点定义（含「未接入」）；端口兼容；成环检测；旁路虚拟连线；节点 ID 生成与默认宽度；发布前编译校验；5 个工作流模板的节点与连线；`GraphEditor`（命令应用、撤销重做 100 步、复制粘贴的 ID 重映射）；草稿编解码。
- 验收: 由源 JS 导出的黄金样例全部一致（定义数、端口、兼容矩阵、拓扑序、旁路结果、编译错误文案）；网页版草稿往返无损；撤销重做随机命令序列测试。
- 估时: 3–4 天

### PC02 · GraphCanvas：视口、绘制与命中
- write: `Sources/LabsGraphCanvas/**`（Render、Viewport、HitTest）、`Tests/LabsGraphCanvasTests/**`
- 依赖: PC00（可用 PC00 的假注册表先行，PC01 完成后切换）
- 参考: React Flow 行为；Figma 专业画布 45:3174 构型；`src/labs-theme.css` 视觉；`docs/16`、`docs/17` 动效与像素基线
- 内容: 视口平移（触控板双指、空格拖动、中键）、缩放 25%–200%（与网页版 ReactFlow 一致，PC00 已实现夹紧；以指针为锚点、捏合）；网格背景；节点外框、标题、执行方标签、端口（按类型着色）、状态角标、旁路与未接入外观；三次贝塞尔连线与选中态；节点、端口、连线命中测试；悬停高亮。
- 验收: 100 节点、150 连线拖动与缩放 60 fps（Instruments 截图入证据）；逐帧测试无闪烁（沿用 T44 的方法）；离屏快照对照。
- 估时: 4–5 天

### PC03 · GraphCanvas：编辑交互
- 集成补充（2026-12-08 PC02 审查）：节点标题与执行方小字间距过紧（见 docs/evidence/PC02 快照），本卡一并调整 `GraphCanvasTheme` 的标题区布局。
- write: `Sources/LabsGraphCanvas/**`（新代码放 `Interaction/`；为接入事件可改 `GraphCanvasView.swift`、`Render/` 与 `GraphCanvasTheme`，`Contracts.swift` 已有公开签名不改）、对应测试（2026-12-08 修订：原 scope 只含 `Interaction/`，接不进事件）
- 依赖: PC02、PC01（命令与撤销）
- 内容: 拖拽连线（只高亮可连端口、非 multi 输入口已占用时拒绝（§3.8-4，原写「替换旧线」与源冲突）、成环拒绝并提示）；节点拖动与 8 pt 吸附、对齐辅助线；框选与 Shift 多选；删除、复制粘贴、全选；节点尺寸调整；小地图与适应窗口、缩放控件；键盘快捷键（与网页版一致并补齐 macOS 习惯：⌘Z/⇧⌘Z/⌘C/⌘V/⌘A/Delete）；空态引导。
- 验收: 交互测试覆盖每条规则；与网页版逐项对照表；撤销重做与画布状态一致。
- 估时: 4–5 天

### PC04 · LabsAlpha：凭证、会话与工作流调用
- write: `Sources/LabsAlpha/**`、`Tests/LabsAlphaTests/**`
- 依赖: PC00、D3
- 参考: `server/alpha-session.js`、`workflow-stream.js`、`index.js` 中 alphaFetch / uploadImage / 文件代理、`shared/alpha-access.js`、`.env.example` 的键名（不读真实值）
- 内容: Keychain `CredentialStore`（项目 4076/4336 × 角色）；导入 `node-canvas.env`；账号会话（沿用官方协议，失效回调）；`run`、`runStream`（断线与超时）、`upload`、`download`（主令牌失败时按源逻辑换令牌重试一次）、`access` 状态映射与中文错误文案。
- 验收: URLProtocol 回放测试覆盖成功、401/403/409、超时、流中断；凭证不落明文（检查数据目录与日志）。有账号时补一次真实 `access` 与小图 `run`。
- 估时: 3–4 天

### PC05a · Runner 与图像类执行器
- write: `Sources/LabsGraphRunner/Runner/**`、`Executors/Image/**`、`Tests/LabsGraphRunnerTests/**`（对应文件）、`tests/fixtures/alpha/image/**`
- 依赖: PC01、PC04（开发期用 MockAlphaTransport）
- 参考: `engine.js` run、`realRun.js`、`m1Run.js`、`referenceJobs.js`、`server/index.js` executeGenerate/executeRefine/历史存档、`creative.js`、`fusion.js`、`separation.js`、`vectorize.js`、`rationale.js`、`styles.js`、`illustrations.js`（select 部分）、`shared/provenance.js`、`shared/refinement.js`
- 内容: `WorkflowRunner`（拓扑序、旁路、并发上限、取消、单节点运行、失败节点定位、重试）；generate、refine（含终稿强化）、creative、style、illustration、rationale、fusion、separation、vectorize 九个执行器；历史存档写入 `<数据目录>/node-canvas/history`，格式与源一致以便新旧互读；来源追溯（provenance）。
- 验收: 回放测试逐个执行器；整图（模板「主视觉生成与精修」「主视觉融合与强化」）在回放下跑通；历史目录可被网页版读取。真实运行待 D6。
- 估时: 5–6 天

### PC05b · 演示文稿链执行器
- write: `Sources/LabsGraphRunner/Executors/Presentation/**`（WKWebView 只放 `WebRender/`，§3.8-2）、对应测试、`tests/fixtures/alpha/presentation/**`
- 依赖: PC01、PC04、PC09（版式资源）
- 参考: `server/slide-style.js`、`deck.js`、`presentation.js`、`presentation-fast.js`、`presentation-quality.js`、`presentation-render.js`、`presentation-archive.js`、`presentation-agent.js`、`shared/slide-style*.js|json`、`shared/deck*.js|json`、`shared/presentation*.js|json`
- 内容: slideStyle、slideStyleAuto、deck 三个执行器；52 种版式选择；HTML 生成与设计复核；HTML 渲染改为 WKWebView 离屏快照（只加载本地文件，拦截其它导航）；存档。
- 验收: 回放测试；模板「品牌演示」整链跑通；生成的 HTML 在沙盒预览中打开，无外部请求。
- 估时: 5–6 天

### PC06 · 画布页面：工具栏、节点库、属性栏
- write: `Sources/LabsDesign/Graph/Panels/**`、`Sources/LabsDesign/Graph/CanvasPage.swift`、Shell 路由一行接入
- 依赖: PC00（可先接假画布），PC02 后联调
- 参考: `src/components/Palette.jsx`、`Inspector.jsx`、`App.jsx` 工具栏（模拟试跑、运行、运行历史、更多、封装为应用）、Figma 45:3174、T38 验收截图
- 内容: `PageScaffold` 下三栏：节点库（分组、搜索、拖入画布、「未接入」折叠）、画布、节点属性（标题、执行方、说明与边界、参数表单按 ParamSpec 生成、旁路开关、端口说明）；工具栏与运行状态；保存状态提示。
- 验收: 拖入、选中、改参、删除全部可用；1280/980 宽快照；只用 LabsTokens/LabsUI。
- 估时: 3–4 天

### PC07 · 节点体与弹窗
- write: `Sources/LabsDesign/Graph/Bodies/**`
- 依赖: PC06、PC05a 的输出形状（可用回放数据先做）
- 参考: `M1Body`、`M2Body`、`RefineNode`、`LabNode`、`FusionBody`、`SeparationBody`、`VectorizeBody`、`PaletteBody`、`StyleBody`、`CharacterBody`、`CreativeBody`、`RationaleBody`、`SlideStyleBody`、`PresentationBody`、`PresentationPreview`、`Lightbox`、`AssetPicker`、`HistoryDialog`、`ExportDialog`、`useResultAutoSize.js`
- 内容: 各节点体的参数控件、候选图网格、选择与派生（如 M1 候选→建 M2 节点）、运行中进度、结果灯箱、素材选择器、运行历史与恢复、导出。
- 验收: 每类节点体在回放数据下截图；派生节点行为与网页版一致；mock 结果显示「模拟」。
- 估时: 6–7 天（可再拆为图像类 / 演示类两人）
- 拆分（2026-12-08，用户冒烟反馈：输入与结果必须能在节点上完成，不能只靠右侧属性栏）：**PC07a** 负责节点体框架、通用输入输出（Brief 文本、图片输入、输出）、图像类节点体（M1/M2/终稿强化/实验节点/创意/设计说明/融合/分离/矢量化/色板/风格/人物）与灯箱，另可在 `CanvasPage.swift` 增加 `bodyViewFor` 委托和少量入口方法，提示词见 [dispatch/PC07a.md](dispatch/PC07a.md)。**PC07b** 负责演示文稿类节点体与预览（复用 PC05b 的 WebRender）、素材选择器（依赖 PC08）、运行历史与导出弹窗。

### PC08 · Labs 联动与持久化
- write: `Sources/LabsDesign/Graph/Integration/**`、docs/04 §9 修订
- 依赖: PC01、D1/D2；素材与任务写入依赖 X04 ProjectStore 写路径（若 X04 未完成，本卡只做草稿与模板，素材/任务留接口并标注未接入）
- 参考: `labs-bridge.js`、`labs-templates.js`、`App.jsx` 持久化、docs/04 §9
- 内容: 草稿按项目自动保存（300 ms 防抖、原子写、损坏回退）与导入 JSON；模板插入；输入节点从项目素材选图；结果存入项目素材；真实执行登记任务（`source:'canvas'`，字段同 docs/04 §9）；跨页导航。
- 补充（2026-12-08，用户冒烟反馈）：画布的每次运行（「运行本节点」与整图真实运行；「模拟试跑」也登记，但标明是模拟）都进入「任务记录」页，显示节点、项目、状态、开始时间与耗时，以及是否为模拟；点击记录进入「专业画布」，恢复运行时的图快照，选中对应节点，显示该次结果（从运行历史存档读取）。运行中的记录实时更新状态，离开画布不影响运行（画布模型已改由窗口持有，见 PC12 冒烟记录）。任务页现在是示例数据，接入后去掉「示例」标记。
- 验收: 两个项目分别编辑互不影响；断电式中断（kill 进程）后草稿可恢复；任务与素材记录可被网页版读取；运行后任务页出现对应记录，点击能回到画布并看到同一张图和同一次结果。
- 估时: 3 天（不含 X04）

### PC09 · 本地资源与本地节点
- write: `Sources/LabsGraphRunner/Local/**`、`Sources/LabsGraphRunner/Resources/**`、`Tests/LabsGraphRunnerTests/`（新增文件）、`tests/fixtures/palette/**`（2026-12-08 补充：测试与黄金样例）
- 依赖: PC00、D4
- 参考: `server/illustrations/`、`server/styles/`、`shared/design-md/`、`shared/palette.js`、`server/vectorize.js`、`server/pose-composite.js`、`index.js` 中 sips 调用
- 内容: 资源打包与清单加载；io.brief / io.image / io.output / design.palette 本地执行（色板提取与源算法一致）；插画与风格目录浏览与本地筛选；SVG→PNG 与 JPEG 转换的原生实现。
- 验收: 色板对同一图片与源 JS 输出一致（黄金样例）；资源清单条目数一致（以源文件为准：插画清单 121 个素材、16 个角色；风格清单 271 个素材，2026-12-08 PC09 核实）；包体积变化写入证据。
- 估时: 2–3 天

### PC10 · 发布与应用库
- write: `Sources/LabsDesign/Apps/**`、`Sources/LabsGraphRunner/Publish/**`
- 依赖: PC01、PC05a、PC08
- 参考: `server/workflows.js`（draft/publish/submit/jobs）、`shared/alpha-publish.js`、`server/alpha-publish.js`、`PublishDialog.jsx`、`Studio.jsx`、`src/studio/*`
- 内容: 封装为应用（编译校验、版本号、表单字段）；应用库页面（项目、应用列表、模板、运行表单、进度、结果与采用）；Alpha 发布准备；与旧版本数据互读。
- 验收: 从模板建图→发布→应用库运行（回放）→结果进任务记录；旧发布版本可见。
- 估时: 5–6 天

### PC11 · 账号与设置接入
- write: `Sources/LabsDesign/Settings/Alpha*.swift`、`Pages.swift` 中账号页的 Alpha 区块；2026-12-08 修订：加 `Sources/LabsAlpha/AlphaLogin*.swift`（登录网络代码不得放 UI 层）、`StyleGuide.swift` 的 `SettingsView` 账号分支一行、PC06 工具栏与属性栏的入口两处小改
- 依赖: PC04
- 内容: 设置窗口「账号」页：登录状态、导入授权配置、各角色工作流可用性检查（对应源 `/api/health`、`AlphaAccessDialog`）；画布中不可用节点的提示指向此处。
- 补充（2026-12-08，对照 alphamate 技能 `scripts/authenticate.sh` 核实）：**账号登录流程**归本卡，源为 `apps/desktop/src/alpha/alpha-login.cjs`，与技能脚本协议一致：`POST /webapi/signin/session` 取 `{token, oneTimeToken}` → 用系统浏览器打开 `/webapi/seaauth/login?token=<oneTimeToken>` → `POST /webapi/signin/session/poll`（body `{token}`）轮询，`state` 为 `AUTHENTICATING` 继续等，`AUTHENTICATED` 时从响应 `Set-Cookie` 取 `session=` → `GET /webapi/profile`（cookie `session=`）返回 200 即有效。源参数：轮询间隔 1.5 s、总超时 180 s、单请求 12 s；状态 restoring / signedOut / waiting / signedIn / signingOut，问题码 expired / restoreFailed / timeout / sessionOnly / clearFailed。会话交给 PC04 的 `AlphaSession` 存 Keychain。**不得**照技能脚本把会话写进 `.env`（违反「账号会话只进 Keychain」）。
- 验收: 未配置、已配置但无权限、可用三态截图；凭证只在 Keychain。
- 估时: 2 天

### PC12 · 集成、性能与总验收
- write: `docs/evidence/PC12/**`、`apps/macos/scripts/**`、跨模块测试
- 依赖: 全部
- 内容: 合并各分支；端到端：新建→模板→编辑→运行→结果入素材→发布→应用库运行；性能（100 节点 60 fps、冷启动）；与网页版逐项对照表；真实 Alpha 跑通（D6）；打包签名。
- 估时: 3–4 天

### PC13 · 节点外观与连线规则对齐 Weavy 参考（2026-12-08 负责人新增）

- 依据：负责人提供的 Weavy 节点系统参考（Figma `Labs-Design` 页 `136:4707`，本地 `docs/research/weavy-2026-12-08/`，T45 产出）。
- **负责人裁定（2026-12-08）**：
  1. **只学结构，保留 Labs 浅色**。参考里的节点解剖、端口位置、尺寸与交互照做；颜色、字体一律用 Labs 令牌，不引入深色画布。
  2. **连线规则完全照 Weavy**：
     - 同一输入接新线时替换旧线（一条可撤销命令）；
     - 类型不匹配允许建线，目标端口显示错误态；
     - 运行时拒绝带错误连线的节点，并给出原因；
     - 自环与环路仍拒绝；发布编译仍拒绝类型不匹配。
  - **规格修正**：本条取代 PC03 依据 `App.jsx` 定的「已占用即拒绝、类型不匹配即拒绝」，属有意偏离网页版。网页版读取含错误连线的草稿不受影响（网页版只在建线时校验）。
- write：
  - `LabsGraphCanvas/**`；
  - `LabsGraphCore/GraphEditor.swift`：只改建线规则；
  - `LabsGraphRunner/Runner/WorkflowRunner.swift`：只加类型错误连线的运行拦截；
  - `LabsDesign/Graph/Bodies/**`；
  - `DesignSystem.swift`：只新增令牌；
  - 测试以 `CanvasAnatomy` 开头，可更新 PC03 中编码旧规则的断言。
- 不做（需数据契约审批）：动态新增端口（「添加图片输入」）、参数暴露成节点。多输入端口只显示连接数。
- 验收：
  - 与 Figma 06 提示词节点、13 模型节点、02 端口状态并排截图；
  - 规则测试：替换可撤销；错误连线可建、可见、运行被拦、发布被拒；
  - 端口在节点外缘也能命中；
  - 令牌扫描；
  - 100 节点计时不退化。

## 5. 并行编排

```
第 0 批（串行）  PC00
第 1 批（并行）  PC01 · PC02 · PC04 · PC09            ← 4 个 agent
第 2 批（并行）  PC03 · PC05a · PC05b · PC06 · PC11   ← PC03 需 PC02；PC05 需 PC01+PC04
第 3 批（并行）  PC07 · PC08 · PC10
第 4 批          PC12（集成负责人）
```

| 方案 | 估算 |
|---|---|
| 总工作量 | 约 50–60 agent·天 |
| 4 个 agent 并行 | 约 3–4 周日历时间（不含 Alpha 账号等待与 X04） |

建议分工：集成负责人（本会话或负责人指定）做 PC00、PC12 与每批合并评审；交互密度最高的 PC02/PC03 给同一个 agent 连续做；PC04/PC05a/PC05b 互相依赖输出形状，尽量同一 agent 或同一批内同步。

## 6. 风险

| 风险 | 应对 |
|---|---|
| 没有可用 Alpha 账号（D6） | 执行类全部以回放测试交付并标注；真实运行列为 PC12 阻塞项 |
| 画布性能（节点体为 SwiftUI 视图） | 只挂载可见且缩放 ≥ 50% 的节点体；PC02 早期做 100 节点压测 |
| 契约漂移 | §3 只由 PC00 与集成负责人修改；其他任务提修订请求 |
| X04 写路径未完成 | PC08 的素材与任务写入留接口、标注未接入，不自行改 workspace.json 结构 |
| 网页版行为细节遗漏 | 每张卡交付附「与网页版逐项对照表」；争议以源码为准 |

## 7. 派发给 agent 的提示词模板

```
你在 /Users/guojing/Codex/Labs Design 工作，任务是 <任务号 名称>。
1. 先读 AGENTS.md、docs/STATUS.md、docs/19-pro-canvas-migration.md 的 §0–§3 与你的任务卡。
2. 只修改任务卡 write: 列出的路径；需要改 §3 契约时停下来说明，不要自行修改。
3. 源实现在 apps/node-canvas/（只读参考），行为以它为准；不得在应用中运行 Node 代码，不新增依赖。
4. UI 文案中文、不用 emoji；任何未真实执行的结果标注 mock 并在界面显示「模拟」。
5. 完成后：swift build && swift test 通过；在 docs/evidence/<任务号>/验收.md 写明做了什么、如何验证、未验证什么；更新 docs/STATUS.md 对应行。
```
