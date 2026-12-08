# 06 · 能力网关(Capability Gateway)

> 目的:把"抓取、抽取、生成、校验、导出"统一成可替换、可观测、可标注 mock 的调用面。
> 设计参考:sea-ai `canvas-platform/sea-ai-gateway.js` 的信封与 provider 路由;design-canvas 的 render/inspect 接口。

## 1. 调用信封

```ts
type CapabilityCall<P = unknown> = {
  capability: CapabilityId;   // 见 §3
  input: P;
  project?: string;
  runId?: string;             // 不传则网关生成
  provider?: ProviderId;      // 不传用注册表默认
  timeoutMs?: number;
};

type CapabilityResult<T = unknown> = {
  ok: boolean;
  capability: CapabilityId;
  provider: ProviderId;       // local | pi | alphamate | mock
  runId: string;
  at: string;                 // ISO
  durationMs: number;
  data: T | null;
  mock: boolean;              // 必须显式;mock provider 恒为 true
  notes: string[];            // 来源、降级、重试等说明;不得清空
  error?: { code: string; message: string; retryable: boolean };
};
```

规则:

1. **mock 不得冒充真实**:`provider === 'mock'` 时 `mock: true`,UI 必须显示"演示数据"角标(AGENTS.md 硬规则 4)。
2. `notes` 用于保留来源与降级说明,禁止把它当装饰清空。
3. 所有调用写日志(脱敏):capability、provider、耗时、结果 ok/mock、runId;不写密钥与完整 prompt。

## 2. Provider 接口

```ts
interface Provider {
  id: ProviderId;
  supports(cap: CapabilityId): boolean;
  call<T>(call: CapabilityCall): Promise<CapabilityResult<T>>;
}
```

| Provider | P0 | 说明 |
|---|---|---|
| `local` | 是 | 确定性本地计算:渲染、检查、导出、抓取、token 抽取 |
| `pi` | 是 | 本机 Pi/Agent 会话(继承 design-canvas 的 model-settings、会话日志) |
| `mock` | 是 | 演示数据;单元测试与断网演示用;必须标注 |
| `alphamate` | P2 | 节点模式的工作流执行(端口 4598),P0 仅预留注册位 |

## 3. Registry(P0 必须实现)

| Capability | Provider | 输入 → 输出 | 说明 |
|---|---|---|---|
| `capture.page` | local | `{url, viewport}` → `Capture` | 抓取 DOM/截图/资产;失败降级为仅截图 |
| `extract.style` | local | `{captureId}` → `StyleSample` | 色板/字体/圆角/间距聚类;不调用模型 |
| `structure.suggest` | pi | `{captureId, modules}` → `WireSection[]` | 区块识别 → 白模候选 |
| `content.fill` | pi | `{project, wireframe}` → `ContentVersion` | Options 填充;必须有看图模型 |
| `generate.design` | pi | `{project, content, style, instruction}` → `Artifact(website)` | 写 CSS+TSX;两轮"渲染→修改" |
| `revise.section` | pi | `{project, artifact, section, instruction}` → `Artifact` | 单区块修订 |
| `verify.render` | local | `{artifact, widths}` → `RenderProof` | 1440/375 渲染 + 截图 |
| `verify.inspect` | local | `{renderProof}` → `InspectReport` | 文案逐字、溢出、图片失败、`.wf-` 残留 |
| `export.website` | local | `{artifact, proofs}` → `ExportRecord` | ZIP + 预渲染 HTML |
| `export.figma` | local | `{artifact}` → `ExportRecord` | P1,经插件协议 |
| `brand.check` | local | `{artifact, styleCard}` → `CheckItem[]` | 安全区/对比度/字号/圆角规则 |
| `layout.adapt` | local | `{board, target}` → `Board` | P1 多画板适配(继承 canvas-platform) |

## 4. 错误模型与重试

| code | 场景 | 处理 |
|---|---|---|
| `not_configured` | 未配置模型/Key | 设置页引导;不自动重试 |
| `image_model_required` | Design 阶段无看图模型 | 阻止进入设计;提示补 `input: ["text","image"]` |
| `timeout` | 模型/渲染超时 | 保留中间产物;可重试一次(幂等键相同) |
| `invalid_artifact` | 生成代码编译失败 | 返回 422 + 编译错误原文;不落版本 |
| `export_gate` | 缺渲染证据 | 拒绝导出并说明 |

- 幂等键:`runId + capability + 输入摘要哈希`;重复请求返回首次结果。
- 重试只对 `timeout` 与网络类错误;生成类不自动重试(避免重复计费/漂移)。

## 5. 与 MCP 的关系

- 网关是内部接口;MCP 是对外工具面(P0 可选,先只读)。
- P0 建议先暴露:`list_projects`、`get_project`、`list_styles`、`get_style`、`get_element`(只读);写操作 `create_prototype/add_page/revise_prototype` 在 P1 评估后开放,并沿用 SpaceDesign 的语义(参考 01 §5)。
- MCP 令牌绑定项目目录(继承 design-canvas access 机制:`scopes`、`permission`、`expiresAt`)。

## 6. P2 预留:节点执行

节点模式不是新网关,而是"按图编排 capability":

```ts
type GraphNode = { id: string; capability: CapabilityId; input: Record<string, unknown> };
type GraphRun = { nodes: GraphNode[]; edges: Edge[]; outputs: OutputRef[] };

interface GraphRunner {
  run(graph: GraphRun, ctx: RunContext): Promise<CapabilityResult[]>;
}
```

P0 要求:capability 输入输出必须是可序列化 JSON;节点执行 = 依次调用同一 registry(禁止旁路)。`packages/graph` 在 P0 只有类型与 `throw new Error('graph: not implemented')`。

## T31 · 现行应用的执行入口

专业画布的 Studio、本机整图试跑和图像节点运行共用编译定义。运行计划保留节点绑定和输入，实际 Alpha 请求由桌面会话授权，新运行时核对已发布版本。分离保存前景和背景候选。矢量化保存预览、SVG 与质量报告。检查工作流绑定会向 Alpha 核对访问权限及最新发布版本。

网站工作台的内容建议由本机 Pi 在无工具模式下执行，仅返回可校验的模块字段。用户采用建议后才写回项目。网站渲染与导出代码使用源项目模块运行时，用户可验证并导出保留交互的站点。浏览、账户授权、远端模型和跨设备共享的可用性由各自环境决定。

## T32 · 网页版 Alpha 授权

网页请求同源本机服务，`POST /api/account/login` 创建官方授权会话并向当前客户端返回一次性跳转地址。多次点击合并同一会话。网页打开官方授权页后，本机服务轮询授权结果并读取账号资料。`POST /api/account/cancel` 终止等待，`POST /api/account/logout` 清除本机运行期会话。客户端通过 `GET /api/state` 获取状态、显示名和故障原因。轮询凭据与会话 Cookie 只由本机服务使用，会话不写入浏览器存储或项目文件。

本机服务复用桌面源码中的授权协议与已有 Alpha 运行适配器。创建会话被官方拒绝时，登录入口显示 HTTP 403、官网链接以及重试入口。超时、过期与取消分别显示对应状态。已授权账号的实际线上工作流运行需使用其有权访问的已发布版本。工作日历可在未登录时明确选择本机模式。
