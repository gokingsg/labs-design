# 04 · 数据模型

> 契约文件位置:`packages/schema/src/`(zod)。本文件是**人读版**;冲突时以代码为准,并立即回改本文件。
> 继承自 design-canvas `packages/schema`,扩展点用 `[新增]` 标注。

## 1. 磁盘布局

```
~/Library/Application Support/Labs Design/
├── settings.json                  # 模型、Key 引用(Key 本体在 Keychain)、端口偏好
├── projects/
│   └── <project-id>/              # 也可为用户选择的任意文件夹(项目自包含)
│       ├── project.json           # Project(指针 + 阶段)
│       ├── wireframe.v<N>.json    # 白模版本(不可变)
│       ├── content.v<N>.json      # 内容版本(不可变)
│       ├── artifacts/
│       │   ├── design.v<N>.json   # 网站设计产物 [新增 kind]
│       │   ├── figmatree.v<N>.json# P1
│       │   └── graph.v<N>.json    # P2 占位
│       ├── assets/manifest.json   # 素材登记(来源、哈希)
│       ├── references/            # 用户给的参考文件
│       ├── captures/<capture-id>/ # 抓取快照(dom.json、screenshot.png、assets/)
│       ├── exports/               # 导出产物目录(不纳入版本)
│       └── .lock                  # 进程锁
├── captures/                      # 独立捕获(不属于某项目时)
├── styles/                        # StyleCard 全局库
│   └── <slug>.json
└── logs/
```

版本规则(继承 design-canvas):

- 版本文件**不可变**;**写新版本 = 写新文件 + 原子 rename**;`project.json` 指向最新。
- 阶段交接先生成快照(`*.snapshot.json`),再写新版本。
- 同一项目同一时刻只允许一个写者(`.lock`,含 pid + 时间;超时 30 s 可抢占并在日志记录)。

## 2. 实体关系

```
Project 1─1 Wireframe
        1─0..1 ContentVersion  (basedOn: wireframe@v)
        1─0..1 Artifact        (basedOn: content@v, kind ∈ website|figmatree|deck|image|graph)
        1─0..N Capture         (webCapture: captureId 引用)
        1─0..N ExportRecord
Project N─1 StyleCard(styleRef,可引用全局库)
```

## 3. 核心 schema(节选)

### 3.1 Project(继承)

```jsonc
{
  "id": "gpu-landing",
  "name": "GPU 集群落地页",
  "stage": "design",              // modules | options | design
  "editing": null,                // 可选:正在编辑的上游阶段
  "wireframe": { "id": "wf", "version": 0, "basedOn": null },
  "content":  { "id": "content", "version": 2, "basedOn": { "wireframe": "wf", "version": 1 } },
  "design":   { "id": "design", "version": 3, "basedOn": { "content": "content", "version": 2 } },
  "designPreferences": { "…": "继承 design-preferences.ts" },
  "webCapture": { "capture": "cap-1729…", "use": "reference" },
  "updatedAt": "2026-12-01T12:00:00Z",
  "schemaVersion": 2              // [新增]数据迁移用
}
```

### 3.2 Artifact(扩展 design-canvas `designVersionSchema`)

```jsonc
{
  "id": "design",
  "version": 3,
  "kind": "website",              // [新增] website | figmatree | deck | image | graph
  "basedOn": { "content": "content", "version": 2 },
  "stylePack": { "id": "brand-labs" },
  "instruction": "深色科技感,克制渐变",
  "tokenOverrides": { "color.accent": "#2f6bff" },
  "system": { "color": { "…": "designSystemSchema" } },
  "code": {                       // kind=website 时必填
    "css": "…",
    "sections": { "hero": "export default function Section({content}) {…}" },
    "direction": "深色、克制的科技感",
    "seen": { "hero": { "…": "写入时依据的 Options 快照" } }
  },
  "sectionOverrides": {},
  "assets": { "hero": { "logo.1.png": { "asset": "asset:logo" } } },
  "createdAt": "…", "model": "…", "runId": "…"
}
```

- `kind=figmatree` 时用 `tree` 字段(P1),`kind=graph` 时用 `graph` 字段(P2,见 §7)。
- `seen` 语义:每个区块代码写入时依据的 Options 内容;用于"Options 改了但设计没体现"的检测(继承设计,不可省)。

### 3.3 ContentVersion(继承)

```jsonc
{
  "id": "content", "version": 2,
  "basedOn": { "wireframe": "wf", "version": 1 },
  "brief": "为 Sea 内部做一个 GPU 集群落地页…",
  "sources": [{ "id": "s1", "type": "text", "label": "需求", "text": "…" }],
  "sections": {
    "hero": { "content": { "title": "…", "sub": "…" }, "status": "agent" }
  },
  "recycle": []
}
```

### 3.4 Capture(从 web-to-figma + design-canvas web-capture 合并)`[新增]`

```jsonc
{
  "id": "cap-1729…",
  "url": "https://example.com",
  "capturedAt": "…",
  "viewport": "desktop",           // desktop | mobile
  "status": "complete",            // pending | complete | failed
  "domPath": "captures/cap-…/dom.json",
  "screenshots": ["captures/cap-…/full-desktop.png"],
  "assets": [{ "id": "a1", "kind": "image", "path": "…", "sha256": "…", "sourceUrl": "…" }],
  "styleSample": {                 // [新增] 抽出的风格线索
    "palette": ["#0b0d12", "#2f6bff"],
    "fonts": ["Inter", "PingFang SC"],
    "radius": { "control": 8, "card": 16 }
  },
  "error": null
}
```

### 3.5 StyleCard`[新增]`

```jsonc
{
  "slug": "labs-dark-tech",
  "name": "Labs 深色科技",
  "subtitle": "深色底 + 单强调色 + 4px 圆角",
  "platform": "web",               // web | app | ppt | miniapp
  "tokens": { "color": { "…": "designSystemSchema.color" }, "type": { "…": "" }, "space": {} },
  "rules": [                       // 语料化设计约束(参考 SpaceDesign)
    "不要装饰性渐变和花哨阴影",
    "强调色只用一种",
    "金额与数字使用 tabular-nums"
  ],
  "previewHTML": "<!doctype html>…",// 可选,生成或手工
  "source": { "name": "…", "url": "…" },
  "tags": ["dark", "tech"],
  "builtin": false,
  "favorite": false
}
```

### 3.6 ExportRecord`[新增]`

```jsonc
{
  "id": "exp-…",
  "project": "gpu-landing",
  "artifact": { "id": "design", "version": 3 },
  "target": "website",             // website | figma | pngpdf | ppt | graph
  "status": "ok",                  // ok | failed
  "runId": "…",
  "model": "…",
  "checks": { "render1440": "ok", "render375": "ok", "inspect": ["text-ok", "no-overflow"] },
  "files": ["exports/gpu-landing-v3.zip"],
  "error": null,
  "createdAt": "…"
}
```

## 4. 不变量(违反即 bug)

1. 版本文件一旦写入不得修改;修正 = 新版本。
2. `basedOn` 必须指向存在的上游版本;上游改动不自动改下游,只标记 `stale`。
3. 设计导出前必须有当前版本在 1440 与 375 两个宽度的渲染证据(`renderProof`),否则拒绝(422)。
4. 项目锁内不得并发写;跨项目互不影响。
5. 所有外部素材必须登记 `assets/manifest.json`(来源 URL 或文件路径 + sha256)。
6. 捕获快照与项目解耦:可被多个项目引用,不随项目删除。

## 5. 状态字段(继承,用于 UI)

```ts
type SectionStatus = 'empty' | 'agent' | 'edited' | 'locked';
type ProjectState = {
  project: Project; wireframe: Wireframe; content?: ContentVersion;
  design?: Artifact; designContent?: ContentVersion;
  dirty: { modules: boolean; options: boolean; design: boolean };
  staleContent: boolean; staleDesign: boolean;
  issues?: string[];
};
```

## 6. 迁移

- 从 design-canvas 迁移的数据:补 `kind: 'website'`、`schemaVersion: 2`、`runId`(可空)。
- 读取旧项目时若缺 `kind`,按 `website` 处理并写回(一次性迁移脚本 `scripts/migrate-v1.ts`)。

## 7. P2 预留:GraphArtifact(只定义,不实现)

```jsonc
// packages/schema/src/graph.ts(P0 只放类型)
{
  "kind": "graph",
  "nodes": [{ "id": "n1", "capability": "kv.candidates", "params": {}, "inputs": [] }],
  "edges": [{ "from": "n1", "port": "images", "to": "n2", "port": "image" }],
  "outputs": [{ "node": "n3", "port": "html" }]
}
```

约束:P0 的 `GraphGenerator` 必须抛 `not implemented`,且 `kind=graph` 的 Artifact 不得进入导出流程;UI 不显示入口(除非负责人开启开关)。

## 8. 团队共享排期（T36，待负责人审阅）

契约文件：`packages/schema/team-calendar.mjs`（常量与校验，无依赖）。实现：`apps/server/src/team/hub.mjs`（中枢）、`apps/server/src/team/client.mjs`（本机服务一侧）。

| 位置 | 字段 | 说明 |
|---|---|---|
| `workspace.json` → `team` | `{mode:'off'\|'host'\|'member', hubUrl, token, member:{id,name}, hub}` | 本机保存。`token` 只在本机服务内使用，`/api/state` 返回前剔除。 |
| `/api/state` → `team` | `{mode, hubUrl, member, members[], error, syncedAt, joinCode?, addresses?}` | `joinCode`、`addresses` 只在主持设备返回。 |
| `/api/state` → `events` | `CalendarItem[]` | 团队模式下为中枢里的排期（约 2.5 秒刷新），否则为本机排期。本机排期在团队模式下保留不动。 |
| `<数据目录>/team/team-hub.json` | `{id, joinCode, members:[{id,name,tokenHash,joinedAt}], events:CalendarItem[], revision}` | 只存在于主持设备。令牌只存 SHA-256。 |

不变量：

1. 团队排期的 `owner` 由中枢按成员令牌写入，客户端提交的 `owner` 被忽略；只有主责成员可修改或删除，修改须带最新 `updatedAt`，否则 409。
2. 成员只能连接私有 IPv4、本机回环或 `.local` 主机，端口必须在 4620–4625。
3. 中枢限制：请求体 64 KB、排期 2000 条、成员 50 人、每个地址 10 分钟内最多 10 次错误加入。
4. 已知边界：中枢不校验 Alpha 令牌，加入码是唯一凭证；用相同名称重新加入会替换该成员之前设备的令牌。

## 9. 专业工作台联动（T38）

| 位置 | 字段 / 接口 | 说明 |
|---|---|---|
| `workspace.json` → `jobs[]` | 新增 `source:'canvas'` | 专业工作台节点真实执行的任务。`version` 为 null，`nodes` 只有该节点。完成后 `candidates[]` 为存入的候选图素材，`result` 为第一张；中断时 `error` 为画板返回的原因。 |
| `POST /api/canvas-jobs` | `{projectId, name, node:{id,title}}` | 节点进入运行时登记，返回任务。 |
| `PUT /api/canvas-jobs/:id` | `{status:'done'|'interrupted', error?, candidates?:[{url,title}]}` | `url` 必须是 `/node-canvas/api/` 下的画板文件；服务端读取后存为未采用素材（`jobId` 指向任务），最多 8 张、每张 15 MB。 |
| 浏览器存储（同源） | `sea-flow-canvas-v2:<Labs 项目 id>` | 画板草稿按 Labs 项目分开保存。 |
| 浏览器存储（同源） | `sea-flow-alpha-project` | 画板使用的 Alpha 项目，Labs「服务连接」与画板共用。 |

### 9.1 原生画布草稿（PC00 · D1，2026-12-08 负责人确认）

原生端（`apps/macos`）不读浏览器存储，画板草稿改存文件：

| 项 | 约定 |
|---|---|
| 位置 | `<数据目录>/canvas/<Labs 项目 id>.json`；上一版另存 `<Labs 项目 id>.json.bak` |
| 写入 | 原子写入（先写临时文件再替换），失败不破坏现有文件 |
| 内容 | 与网页版 `sea-flow-canvas-v2:<项目 id>` 同构：`{schemaVersion, nodes, edges, viewport}`；网页版没有 `schemaVersion`，读取时视为 1，高于当前版本拒绝读取 |
| 节点 | `{id, type, position:{x,y}, style?, width?, height?, data:{defId, params, bypass}}`；运行态 `status`/`output` 不入盘 |
| 连线 | React Flow 连线对象原样保存（`id, source, sourceHandle, target, targetHandle` 及 `type` 等其它字段）；选中态不入盘 |
| 未知字段 | 原样保留并写回（Swift 侧 `extra`），保证网页版草稿往返不丢字段 |
| 旧草稿 | 网页版不改动（D2）；原生画板提供「导入 JSON」，文件格式同上 |

Swift 类型：`LabsGraphCore.GraphDocument` / `GraphNode` / `GraphEdge`（docs/19 §3.1）。读写实现由 PC08 完成。

### 9.2 原生画布运行记录（PC08）

原生应用只写 `<数据目录>/canvas/jobs.json`，不写 `workspace.json`。文件为 UTF-8 JSON 数组，最新在前，原子替换，每次最多保留 500 条（按开始时间淘汰最旧的记录，不删除历史素材）。数组里的每一条与浏览器 `source:'canvas'` 任务共享基础结构：

| 字段 | 类型 / 语义 |
|---|---|
| `id`, `name`, `projectId` | 小写 UUID、节点名或整图运行名、Labs 项目 ID。未归属时为 `unassigned`，不是实际的 Labs 项目 ID。 |
| `source`, `version`, `inputs` | 固定为 `"canvas"`、`null`、`{}`。画布输入保存于运行前快照的节点参数；不采集 Alpha 会话或令牌。 |
| `nodes`, `currentNode`, `completed` | `nodes:[{id,title}]`，单节点任务仅登记发起节点，整图按草稿节点次序；`currentNode:string|null` 是打开结果的定位点（完成时优先定位失败节点）；`completed:string[]` 为 `done` 的已登记节点 ID。 |
| `createdAt`, `status` | 开始时间（ISO 8601 UTC）；`running` 运行中、`done` 完成、`error` 失败、`interrupted` 中断。`workflow`（可选）：运行所在的工作流名称——一个项目可有多份工作流（用户决定 2026-12-09），已绑定文件夹的项目存于「工作流/<名称>.json」，未绑定的存于数据目录 `canvas/<项目>.json`（主视觉）与 `canvas/<项目>@<名称>.json`；早期记录没有该字段，读作「主视觉」；任务记录按「项目 · 工作流」分组，节点最近结果也只在同一工作流内带回。`mode` 新记录只有 `node`（运行本节点）与 `live`（运行整图）；`simulate` 只出现在早期记录里（原生 app 自 2026-12-09 不再提供模拟试跑，界面也不再区分模拟与真实结果）。**规格修正（2026-12-09，用户决定）**：产品不设 `review`「待复核」状态，节点执行状态与任务状态都只表达成功或失败；早期写入的 `"review"` 读取时按 `done` 处理（节点 `RunStatus` 与任务状态同此规则）。原生的 `error` 比网页版更细，X04 合并时须显式映射。 |

原生扩展：

| 字段 | 类型 / 语义 |
|---|---|
| `mode`, `mock`, `alphaProjectId` | `node` 单节点、`live` 整图真实执行、`simulate` 整图模拟。`mock:bool` 标记模拟试跑或含模拟输出的运行（包括回放）；`alphaProjectId:string` 独立于 Labs 项目。 |
| `finishedAt`, `durationMs`, `error` | 结束时间（ISO 8601 UTC）、整数毫秒、错误或中断原因，未取得值为 `null`。启动时遗留的 `running` 原地改为 `interrupted`，`error` 为「应用退出时运行未完成」，结束时刻与耗时未知。 |
| `historyIds` | `string[]`，本次输出引用且本次运行新写入的存档目录 ID；实际文件位于 `<数据目录>/history/<id>/`，不会写进项目素材。 |
| `candidates` | `[{url,title}]`，本机结果图的引用，`url` 形如 `/api/history/<id>/<file>`。模拟内联图和没有落到历史目录的平台链接不作为本机候选条目。它不是浏览器任务里的素材 ID。 |
| `outputs` | 以节点 ID 为键的结果摘要：`{status, mock, notes?, durationMs, ports, result?, resultType?}`。包括单节点结果直达推送的下游节点；`ports` / `result` 保留 JSON 结果形状和存档引用，供节点体与属性栏展示，不重新执行。 |
| `app` | 可选 `{id,name,version}`。PC10 发布应用发起的运行使用 `mode: "live"`、`source: "canvas"`，记录 ID 与应用库运行 ID 相同；任务页显示「应用 · 名称 v版本」，打开时定位到应用库原版本、原运行。旧记录缺少该字段仍可读取，顶层 `version` 保持 `null`。应用库版本和自己的运行状态存于 `<数据目录>/apps/workflows.json`（网页版结构）。 |
| `draft` | 运行开始时的整图快照，与 §9.1 格式相同，包含视口和未知字段，不含节点运行态。普通打开记录只选中现图节点并恢复展示态；节点缺失或类型不匹配时须显式选择恢复快照，且可以撤销。 |

X04 按 `id` 幂等迁入项目存储，处理未归属项和状态映射，并实现 `CanvasProjectAssetWriting`。PC10 如通过画布运行器触发整图真实运行，可复用同一套开始、结束登记钩子；已发布版本仍由 PC10 管理。

## 10. 已退役字段（T39）

`workspace.json` 中的 `graphs`（Labs 内置编辑器草稿）与 `studio`（本机 Studio 版本）不再读写，旧数据原样保留，`/api/state` 仍会带出但前端不使用。对应接口 `/api/graphs/*`、`/api/studio`、`/api/runs`、`/api/handoff`、`/api/alpha/workflow-check` 已删除。`jobs[]` 中历史的本机 Studio 任务仍可在任务记录查看。

## 11. 原生项目文件夹与素材（A0，2026-12-09，用户已确认）

> 规划与取舍见 `docs/20-project-assets-plan.md`；Swift 契约 `apps/macos/Sources/LabsProjectStore/Contracts.swift`，冲突时以代码为准。
> 本节实现 §1「项目也可为用户选择的任意文件夹（项目自包含）」在原生应用中的落地。只影响原生应用；网页版与 `workspace.json` 不变。

### 11.1 项目文件夹

创建项目时绑定一个本地文件夹（默认 `~/Documents/Labs Design/<项目名>/`，可改；必须为空或不存在）。文件夹自包含：拷到别处用「打开项目文件夹」即可恢复。

```
<项目文件夹>/
├── 工作流/<名称>.json        画布文件，内容即 GraphDocument JSON（与 canvas/<项目ID>.json 相同格式），一个项目可多张
├── 产出/<YYYY-MM-DD HHmm> <节点或运行名>[（模拟）]/<候选标题>.png
├── 素材/参考/ 素材/选用/ 素材/引用/
├── 导出/
└── .labs/
    ├── project.json          ProjectManifest
    ├── assets.json           [AssetRecord]
    ├── runs.json             运行记录数组（格式同 §9 原生 jobs.json 条目，最多 500 条），由 A2 定义写入
    ├── history/<运行ID>/meta.json  运行存档元信息；图片在 产出/
    ├── trash/<素材ID>.<ext>  废纸篓，30 天后清除
    └── .lock                 {"pid":…, "host":"…", "startedAt":"…"}
```

- 所有 JSON 为 UTF-8，日期为 ISO 8601，写入一律「临时文件 + 原子替换」。
- 读到未知字段忽略；`formatVersion` 高于应用支持版本时只读打开并提示。
- 用户可见名称（目录、文件）去掉 `/ : \` 与控制字符，最长 80 字；重名追加「 2」「 3」。

### 11.2 ProjectManifest（`.labs/project.json`）

`{formatVersion:1, id, name, brief, style, createdAt, updatedAt}`。`id` 为小写 UUID；从旧数据迁入的项目沿用原 ID。

### 11.3 AssetRecord（`.labs/assets.json` 数组元素）

| 字段 | 说明 |
|---|---|
| `id` | `ast_` + 16 位小写十六进制 |
| `path` | 相对集合根目录，`/` 分隔 |
| `sha256`、`mime`、`bytes`、`width?`、`height?` | 文件指纹与基本信息；同一集合内 sha256 唯一（废纸篓里的也算） |
| `kind` | `image` · `design` · `capture` · `file` |
| `name` | 显示名 |
| `origin` | `{"type":"canvasRun",projectId,workflow,runId,nodeId}` · `{"type":"upload",filename?}` · `{"type":"capture",url}` · `{"type":"website",projectId,version,artifact}` · `{"type":"reference",projectId?,projectName?,assetId}` · `{"type":"legacyImport",source,legacyId}` |
| `mock` | 模拟结果；界面必须标注（AGENTS 硬规则 4） |
| `tags`、`createdAt`、`trashedAt?` | `trashedAt` 非空时文件位于 `.labs/trash/` |

存放子目录由来源决定：`canvasRun`、`website` → `素材/选用/`；`reference` → `素材/引用/`；其余 → `素材/参考/`。用户在访达里改名或移动素材时，按 sha256 在 `素材/`、`产出/` 下找回并更新 `path`。不自动登记用户直接放进文件夹的文件。

### 11.4 公共素材库与项目索引（应用数据目录）

```
~/Library/Application Support/Labs Design/
├── project-index.json   [{id, name, bookmark(base64), lastPath, lastOpenedAt}]，文件夹书签用于找回被移动的项目
└── library/             公共素材库：素材/… + .labs/assets.json，结构同项目文件夹的素材部分
```

原有 `projects.json`、`canvas/<项目ID>.json`、`canvas/jobs.json`、`history/` 由 A7 复制迁入项目文件夹后只读保留。

### 11.5 保存与引用

- 统一入口 `AssetSaving.save(AssetDraft, to: .project(id) | .library)`；同一集合内 sha256 相同则不重复保存，返回已有记录（`alreadyExisted = true`，在废纸篓则恢复）。
- 节点参数引用素材写作 `asset:<项目ID>/<素材ID>` 或 `asset:library/<素材ID>`。跨项目引用时先把文件复制进本项目 `素材/引用/`（来源 `reference`），参数里只写本项目的引用，保证文件夹自包含。
- 旧的 data URL 参数继续可读、可运行；导出给网页画板时把 `asset:` 展开为 data URL（A3）。

### 11.6 节点参数中的素材引用

- 从素材选择器添加的参考图在 `node.data.params.images` 中仅存 `asset:<当前项目ID>/<素材ID>`；其他项目和公共库的图先复制到当前项目，再引用副本。未归属画布从公共库选图时存 `asset:library/<素材ID>`。手动上传仍存 data URL，旧画布不迁移。
- 预览在后台把引用解析为本地文件并加载缩略图。运行时，宿主在后台展开节点参数（含任意嵌套对象与数组）的引用，把含 data URL 的副本交给运行器。引用无法解析时中止执行并提示重新选择。项目自动保存与运行记录的 `draft` 快照保留原参数。
- 导出的工作流 JSON 在后台展开引用，便于在另一台电脑打开。无法读取的素材保留原引用并提示数量，不影响导出其余内容。

## 12. 原生节点目录分叉与附加端口（2026-12-10，负责人决定）

节点目录 `apps/macos/Sources/LabsGraphCore/NodeCatalog.generated.swift` 原由 `tests/fixtures/graph/export-graph-fixtures.mjs` 从源项目 node-canvas 生成。自本日起原生端在本仓库手工维护，源项目不动；`GoldenGraphTests` 只对照未改动的节点，改动部分另行断言。

### 12.1 色板输出

- `design.palette` 的输出由 `palette:palette` 改为 `image:image`（五色纵向等分堆叠的纯色 PNG，data URL，1000×1000）与 `text:text`（每行一色：`#124176 主色 45%`）。节点结果（`result`、`resultType: palette`）不变，仍用于节点内展示与编辑。
- `design.slideStyle` / `design.slideStyleAuto` 去掉 `palette:palette?` 输入；工作流的 `palette_json` 传空串。
- `PortType.palette` 只作结果类型保留（旧运行记录可读），任何端口不再使用。
- 读草稿时去掉指向已不存在端口的连线（`NodeRegistry.droppingDanglingEdges`），提示条数，下次保存写回。
- 发布导出对照数据 `tests/fixtures/publish/alpha.json` 的 `scopes` 按原生行为更新，不再由 `export.mjs` 重新生成。

### 12.2 附加端口

- 端口名 `extra1`…`extra5`，类型 `PortType.extra`，只接 `text` / `brief` / `image`。不写进节点目录：按当前连线算出，显示数 = 已接最高序号 + 1，最多 5（`ExtraPorts`、`NodeRegistry.definition(for:edges:)`）。草稿只存连线的 `targetHandle`，无新增字段。
- 适用节点：`M1`、`M2`、`M2.finish`、`image.separate`、`image.fusion`、`image.vectorize`、`design.rationale`、`design.presentation`、`design.slideStyle`、`design.slideStyleAuto`。输入节点、测试节点、色板与输出节点不加。
- 运行（`ExtraInputs`）：文字按端口序号拼接，以「附加要求：」接在节点自己的提示后面（M1 的 brief、M2 的修改指令、融合要求、设计说明补充背景、PPT 的 brief）；图片并入参考图（M1 参考图共用 6 张上限、PPT 样式 refs、整套演示 attachments）。节点用不上的内容写进结果说明，不静默丢弃。前景背景分离不并入附加文字：线上工作流把「要保留的主体」直接填进「提取 / 移除这些元素」的提示，混入要求会被当成元素。
- 发布版暂不支持附加端口：编译时遇到接到 `extra*` 的连线报「发布版暂不支持附加端口」。

## 13. 原生工作日历（K0，2026-12-10，docs/21）

契约：`apps/macos/Sources/LabsCalendarCore/Contracts.swift`（只用 Foundation）。

| 文件 | 内容 | 说明 |
|---|---|---|
| `<数据目录>/calendar/events.json` | `{version:1, events: CalendarItem[], importedLegacy?: string[]}` | 原生排期的权威存储。`CalendarItem` 键名与网页版一致（见 §8 与 `apps/renderer/src/types.ts`），原生新增可选 `order`（泳道排序权重，小者在上）；`level`（优先级 `"P0"`–`"P3"`，P0 最高）为原生新增可选字段，取代界面上的主排/次排：未设时网页版次排视为 P3、其余视为 P2，新建默认 P2；`priority` 仍原样读写以便与网页版互通，原生新建一律 `primary`。会议只记时长：原生新增可选字段 `minutes`（分钟，半小时一档、最长 8 小时由界面限制，校验上限 24 小时），不记开始时间；保存时 `fromTime`/`toTime` 一律写空串，网页版或旧数据带的起止时间在读入校验时换算成 `minutes`。注意：这种会议条目网页版校验不通过，以后做团队共享（K5）时要同步网页版规则。`url`（原稿链接）在原生端选填，可为空串，填写时须为 HTTP(S)（网页版仍为必填，导入时空链接照样接受）。原子写入；更新须带原 `updatedAt`，不一致即冲突；只有 `owner` 能改和删。`importedLegacy` 记录已导入过的旧文件路径，保证只导入一次。 |
| `<数据目录>/calendar/google-cache.json` | `{version:1, syncedAt, calendars:[{id,summary,primary,selected}], events: ExternalCalendarEvent[]}` | K4：Google 日程只读缓存。不进 `events.json`、不进团队共享。不存任何令牌。 |

`<数据目录>` 为 `~/Library/Application Support/Labs Design`（与 `CanvasDataDirectory.live` 相同）。旧网页版 `workspace.json` 的 `events` 只读导入，原文件不改。

## 14. 原生网页抓取（CP0，2026-12-11，docs/23，待负责人审）

契约：`apps/macos/Sources/LabsWebCapture/Contracts.swift`。

| 位置 | 内容 | 说明 |
|---|---|---|
| `<项目>/抓取/<yyyyMMdd-HHmmss>-<域名>/` | `capture.json`（`CaptureManifest`）、`figma-import.json`、`pc.png` / `mobile.png`、`pc-thumb.png` / `mobile-thumb.png` | 一次抓取一个文件夹；同名时追加 `-2`、`-3`。先写临时目录（`.capture-*`）再整体改名。`figma-import.json` 与网页版同构：`{"format":"labs-figma-capture/1","url","title","headings","views":{"pc":{"dom","assets"}}}`，`assets` 键为 `<sha256>.<ext>`，值 `{sha256,mime,data(base64),bytes}`；DOM 内图片与背景写作 `/web-assets/<sha256>.<ext>`。整页截图高度上限 16384 px，超出截断并在清单警告。 |
| `<项目>/.labs/captures.json` | `CaptureRecord[]`（`id`、`folder`、`url`、`title`、`capturedAt`、`status`（`ok`/`partial`）、`views`、`mode`（`quick`/`interactive`）） | 列表用索引；索引丢失或损坏时扫描 `抓取/` 下的 `capture.json` 重建。原子写入。 |
| `<数据目录>/captures/<同上>/`、`<数据目录>/captures/index.json` | 同上 | 不归属项目的抓取。 |

- `CaptureManifest` 字段：`schemaVersion`(1)、`id`、`url`、`finalURL`、`title`、`headings`、`capturedAt`、`mode`、`scripts`、`status`、`views`（键 `pc`/`mobile`，值含页面宽高、截图与缩略图文件名、统计、字体、素材数、警告）、`warnings`、`failures`、`notes`、`engine`。日期 ISO 8601。
- 移入废纸篓：项目内移到 `.labs/trash/`，不归属时用系统废纸篓。
- 存入素材：截图与页面图片经 `AssetCollection.add`，`origin = {"type":"capture","url":...}`，进 `素材/参考`（§11.3），不改抓取目录。
- 抓取目录不进 `assets.json`，用户在访达里删除抓取文件夹后，列表在下次重建索引时去掉该条。

## 15. 原生网站画布（WC00，2026-12-11，docs/22，负责人已确认 2026-12-11）

契约：`apps/macos/Sources/LabsWebsiteCore/Contracts.swift`（模型与记录）、`apps/macos/Sources/LabsDesign/Website/WebsiteContracts.swift`（存储协议）。冲突时以代码为准。只影响原生应用；网页版 `workspace.json` 中的 `sections` 不读不写。

| 位置 | 内容 | 写入 |
|---|---|---|
| `<项目>/.labs/website.json` | `WebsiteDraft`：`schemaVersion`(2)、`appearance`（可空）、`style`（站点风格 id，可空）、`blocks`、`assetGroups`、`updatedAt` | 原子写入；写前把旧文件留作 `website.json.bak`；主文件损坏时读 `.bak` |
| `<项目>/.labs/website-versions.json` | `WebsiteVersionRecord[]`：`id`（`v<N>-<runID>`）、`version`、`runID`、`createdAt`、`style`、`blockCount`、`widths`、`checks`（`kind`、`width`、`passed`、`detail`）、`folder`、`snapshot`（当时的草稿） | 渲染成功后追加；「当前版本」不落盘，核对 v2 快照的区块、可选设计参数和解析后的有效风格 |
| `<项目>/产出/网站/v<N>-<runID>/` | `index.html`、`css/site.css`、`assets/<素材ID>.<ext>`、`preview-1440.png`、`preview-375.png`、`manifest.json`（版本记录，不含 `snapshot`） | 先写 `.render-<runID>/`，完成后整体改名；失败删除临时目录 |
| `<项目>/导出/<项目名>-网站-v<N>.zip` | `index.html`、`css/site.css`、`assets/…` | 先写 `.` 开头的临时文件再改名；重名追加「 2」「 3」 |
| `<项目>/.labs/website-exports.json` | `WebsiteExportRecord[]`：`id`、`version`、`at`、`file`、`status`（`ok`/`blocked`）、`error` | 每次导出追加 |

- **区块**：`WebsiteBlock` 的字段为 `id`（`blk_` + 8 位十六进制）、`preset`、`name`、`layout`、`elements`。
  - `layout` 的字段为 `arrangement`、`align`、`mediaSide`、`columns`、`width`、`spacing`、`surface`、`crop`（可空）。
  - 元素 `BlockElement` 的字段为 `id`（`el_`）、`kind`、`variant`、`text`、`href`、`asset`、`alt`、`display`、`items`。
  - 条目 `ElementItem` 的字段为 `id`（`itm_`）、`title`、`text`、`meta`、`href`、`asset`、`alt`。
  - 取值与上限见 docs/22 §3.1。
- **图片引用**：一律写 `asset:<项目ID>/<素材ID>`（§11.5），只引用当前项目的素材。生成站点时拷入 `assets/`，HTML 中写相对路径。
- **素材分组**：不新增 `AssetRecord` 字段，用 `tags` 中的 `网站分组:<分组名>` 表示；分组顺序存在草稿的 `assetGroups` 里。
  - 改名或删除分组只改动这个前缀的标签，不删除素材。
  - 抽屉拖入的文件经 `AssetCollection.add` 存入，`origin = {"type":"upload","filename":…}`。
- **保存到素材库**：渲染截图与导出包保存到素材库时，`origin = {"type":"website",projectId,version,artifact}`，进 `素材/选用/`（§11.3）。
- **兼容**：读到未知字段忽略；`schemaVersion` 高于应用支持的版本时只读打开并提示。

### 15.1 设计参数与兼容（WC25，2026-12-13 已批准）

- 草稿与版本快照使用相同的 v2 结构。`appearance` 下所有字段均可省略。`accent` 是 #RRGGBB 强调色，`titleSize` 为主标题字号 32–108，`bodySize` 为正文字号 14–24，`spacing` 为基础间距 10–32，单位为 CSS 像素。`serif` 为布尔值，开启时标题使用衬线字体。无覆盖值时由站点风格决定。
- 区块的 `layout.crop` 可用 natural、landscape、portrait、square、contain，分别表示原比例、16∶9、4∶5、方形和完整显示。缺省沿用元素原有规则。
- v1 草稿打开后在内存中升级，不因读取改写磁盘。下次修改保存写 v2 并保留备份。旧版本可查看截图和恢复，恢复时升级草稿，必要时固定原来的有效项目风格。未经过新校验的 v1 快照不能直接当作当前交付版本。高于支持版本的草稿继续只读保护。
- 页内链接沿用 `href` 保存 `#blk_…`。条目切换展示方式保留原值，仅按当前展示方式读取可见字段。临时预览与 AI 候选不写入版本记录。

## 16. 网站来源（WC11，2026-12-11，docs/22 §7，负责人已确认位置）

网站画布自己采集的网页，与 §14 网页抓取在产品上独立：不写 `抓取/`，不进网页抓取列表与索引。契约：`apps/macos/Sources/LabsWebsiteCore/SourceContracts.swift`、`apps/macos/Sources/LabsDesign/Website/WebsiteContracts.swift`（来源一节）。冲突时以代码为准。

| 位置 | 内容 | 写入 |
|---|---|---|
| `<项目>/.labs/website-sources/<来源id>/source.json` | `{ "record": WebsiteSourceRecord, "kit": WebsiteSourceKit }` | 整个来源目录先写 `.tmp-<来源id>/` 再改名；失败删除临时目录 |
| 同目录 `screenshot.png`、`thumbnail.png` | 1440 宽度整页截图与首屏缩略（宽 400） | 同上，可缺 |
| 同目录 `images/<sha256 前 16 位>.<ext>` | 静态图片（png / jpeg / webp / gif） | 同上，同内容只存一份 |
| 同目录 `icons/<sha256 前 16 位>.<svg\|png>` | 图标：SVG 原文或边长不超过 96 px 的小位图 | 同上 |

- **来源 id**：`src_` + 8 位小写十六进制。`record` 字段：`id`、`url`、`finalURL`、`title`、`capturedAt`（ISO 8601）、`status`（`complete` / `partial`）、`counts`（texts、icons、images、colors、sections）、`warnings`。
- **kit**：`schemaVersion`(1)、`texts`（`id` txt_、`role` heading/body/button/link/navigation/caption、`level`、`text`、`href`）、`icons`（`id` ico_、`file`、`mime`、`width`、`height`、`label`）、`images`（`id` img_、`file`、`mime`、`width`、`height`、`alt`、`bytes`）、`colors`（`hex` #RRGGBB、`role` background/surface/text/accent/border、`share`）、`sections`（分段结构，见 docs/22 §7.3）。上限：文案 400、图标 120、图片 120、颜色 12、分段 32。
- **不进素材库**：来源里的图片和图标只在网站画布的素材面板出现。用户把它拖进区块或用「生成白模初稿」时，才经 `AssetCollection.add` 存进项目素材，`origin = {"type":"capture","url":<finalURL>}`；SVG 图标先转成 256 px 的 PNG。按内容哈希去重。
- **删除来源**：整个来源目录移到系统废纸篓；已存进项目素材的图片不受影响。
- **兼容**：未知字段忽略；`kit.schemaVersion` 高于支持版本时该来源只读显示。
