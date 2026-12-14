# 09 · 任务卡(供多 agent 并行领取)

### T42 · 原生 Demo 视觉与动效对齐

- write: `apps/macos/Sources/LabsDesign/**`、`apps/macos/Tests/**`、`apps/macos/Package.swift`、`apps/macos/scripts/**`、`apps/macos/开发日志.md`、本卡、`docs/STATUS.md`、`docs/evidence/T42/`。
- 范围：依现有 E3/E4 实机基线重整原生外壳、密度、卡片、搜索筛选、浮层和设置；统一交互动效及减少动效。只改 UI，不迁移业务或改写用户数据，不新增依赖。
- 验收：Swift Release 构建；关键页 1280/980 宽快照；组件动效与减少动效检查；记录静态实拍与近似动效的证据边界。
- 反馈修订：放慢整体交互，移除 Tab 按压闪暗、选中字重变化和整页重复淡入；保持原写作用域。


> 规则:领取前读 `AGENTS.md`;每个任务卡有唯一 ID、写作用域、依赖、验收。
> 状态以 `docs/STATUS.md` 为准;本文件只定义任务内容,不改状态。
> 并行策略:同 lane 内串行,跨 lane 可并行;`packages/schema` 改动必须单独提交并由负责人 review。

## Lane D · 数据契约

### T12 schema 扩展与迁移
- write: `packages/schema/**`, `scripts/migrate-v1.ts`
- 依赖: 无(最先做)
- 内容: 从 design-canvas 拷贝 schema;新增 `Artifact.kind`、`Capture`、`StyleCard`、`ExportRecord`、`graph` 占位类型;写一次性迁移(补 `kind:'website'`、`schemaVersion:2`);导出 JSON Schema。
- 验收: 单测覆盖 kind 枚举、迁移幂等;`docs/04` 与代码一致;不破坏既有必填字段。

## Lane E · 引擎

### T13 render 引擎迁入
- write: `packages/render/**`
- 依赖: T12
- 内容: 拷贝 `createRenderer`/`compileSection`/`inspect`/`export`;适配 Labs 数据目录与 Artifact 类型;保留双宽门禁。
- 验收: 对示例设计产出 1440/375 截图 + inspect JSON;编译失败返回 422 语义(错误原文)。

### T14 modules 迁入
- write: `packages/modules/**`
- 依赖: T12
- 内容: 32 模块 + `module-schematics.tsx`;保留"新增模块必须补示意图"的约定。
- 验收: 模块库能渲染全部缩略图;类型检查通过。

## Lane B · 服务

### T04 项目存储与锁
- write: `apps/server/src/services/{storage,projects,project-folders,file-lock}.ts`
- 依赖: T12
- 内容: 版本文件原子写、快照、`.lock`、最近项目、从 URL 新建项目入口。
- 验收: 并发写被锁拒绝;崩溃后不产生半文件;恢复测试通过。

### T05 API 骨架
- write: `apps/server/src/{server,main}.ts`
- 依赖: T04
- 内容: `/api/health`、`/api/state`、`/api/projects/*`、`/api/settings/*`;错误码统一;SSE 推送项目变更。
- 验收: 每个路由有单测;错误返回 `{code,message,retryable}`。

### T06 能力网关
- write: `apps/server/src/gateway/**`
- 依赖: T12
- 内容: 信封、registry、`local`/`mock` provider、日志脱敏、幂等键;`pi` provider 先接现有会话。
- 验收: mock 调用 `mock:true` 且 UI 可识别;超时/重试策略有单测;日志不含 Key。

### T07 导出服务(网站)
- write: `apps/server/src/services/export*.ts`
- 依赖: T13
- 内容: website 目标:门禁(双宽)、ZIP 结构、manifest、ExportRecord。
- 验收: 缺渲染时 422 且列出缺项;导出包离线可打开;记录进历史。

## Lane A · 壳

### T01 Electron 壳
- write: `apps/desktop/src/{main,preload}.ts`, `apps/desktop/package.json`
- 依赖: T05(可并行开发,联调在 T05 后)
- 内容: 单实例锁、窗口(1120×820、hiddenInset)、菜单、`will-navigate` 拦截、preload 白名单。
- 验收: 二次启动聚焦已有窗口;非白名单导航被阻止;preload 无 Node 暴露。

### T02 服务进程管理
- write: `apps/desktop/src/process/**`
- 依赖: T01
- 内容: fork 服务(`ELECTRON_RUN_AS_NODE`)、端口分配(4600 起)、健康检查、退出清理、崩溃重启上限 3。
- 验收: 端口占用顺延;杀服务后自动重启一次;退出不残留进程(检查 ps)。

### T03 打包与签名
- write: `apps/desktop/build/**`, `scripts/release.*`
- 依赖: T02,T15, T13
- 内容: arm64 DMG;entitlements;Chromium 资源;不做自动更新。
- 验收: 产物可冷启动;签名/公证步骤文档化;不含调试源映射。

## Lane C · 前端

### T08 六段 IA 壳
- write: `apps/renderer/src/{App,shell}/**`
- 依赖: T05
- 内容: 侧栏六段 + 底栏导出/设置;项目切换;全局通知;空态。
- 验收: 六页可导航;刷新保持当前项目;空态有下一步动作。

### T09 Workbench
- write: `apps/renderer/src/pages/workbench/**`
- 依赖: T08,T14
- 内容: 三阶段(白模/内容/设计)、拖拽排序、变体、PI 对话、检查报告、双宽预览、`mode` 占位。
- 验收: 一句话驱动端到端;Options 改动出现同步提示;只读阶段不可编辑。

### T10 Inspirations + Styles
- write: `apps/renderer/src/pages/{inspirations,styles}/**`
- 依赖: T08
- 内容: 瀑布流 + 详情抽屉;风格卡栅格 + token/规则详情 + 应用。
- 验收: 断网展示本地模板;应用风格后进入设计阶段生效。

### T11 Settings + Agents
- write: `apps/renderer/src/pages/{settings,agents}/**`
- 依赖: T08
- 内容: 6 个设置 tab;Agent 检测与 MCP 片段复制;诊断页。
- 验收: 检测结果准确;复制片段可用;诊断显示端口/健康/最近失败。

## Lane F · 捕获

### T15 capture 引擎
- write: `packages/capture/**`, `apps/server/src/services/capture/**`
- 依赖: T12
- 内容: 从 web-to-figma 迁 `snapshot/*`(导航、截图、DOM、资产);输出 `Capture`;失败降级仅截图。
- 验收: 真实站点 60 s 内产出;资产登记 sha256;超时/证书错误有原因。

### T16 Capture 页面
- write: `apps/renderer/src/pages/capture/**`
- 依赖: T15,T08
- 内容: URL 输入、进度、原稿对照、白模候选、导入项目。
- 验收: 捕获→导入→Workbench 白模出现区块;可"仅存参考"。

## 交叉

### T17 端到端测试
- write: `tests/e2e/**`
- 依赖: T09,T07
- 内容: 新建项目 → PI 填 Options → 设计 → 双宽渲染 → 导出;失败路径(无看图模型、缺渲染导出)。
- 验收: 稳定通过(连续 3 次);失败路径断言明确。

### T18 文档与看板
- write: `docs/**`(STATUS、evidence 索引)
- 依赖: 贯穿
- 内容: 每里程碑后更新 STATUS、记录证据、修正规格。
- 验收: 任一 agent 仅读文档即可接手当前进度。

### T19 · 设计服务产品规划与 Page 1 白模修订
- write: `docs/05-ia-and-pages.md`（本轮产品方案）、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`（交接）、`docs/evidence/T19/`（白模验收），以及 Labs Design 的 Figma Page 1。
- 范围：核对 sea-ai-design-transformation、design-canvas 与 web-to-figma 的本地实现。以 sea-ai 的能力分发和任务生命周期规划统一前台，以 Alpha Intelligence 为主要智能后台，保留网站生产与采集所需的本机执行。
- 验收：原白模使用一致的分组导航。能从服务入口分别演示网站和图像流程，查看授权、输入阻断、断线恢复与成果归档。复核导航、链接、文字边界及关键页面画面。
- 此卡交付产品规划和白模。工程迁移、数据契约变更与在线工作流发布另行排期。

### T20 · 专业节点画布与应用发布

- write: Labs Design 的 Figma Page 1、`docs/05-ia-and-pages.md`（现行产品层级）、`docs/02-product-and-scope.md` 与 `docs/08-roadmap.md`（区分产品规划与工程排程）、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`、`docs/evidence/T20/`。
- 范围为节点编辑、按项目绑定 Alpha 能力、本机 Studio 发布及运行、Alpha 在线前端交接，并将原有网站、素材和交付页面接回新的主入口。
- 验收时从评审首页进入画布，走查添加、连线、试跑、发布、独立运行表单、版本与交接，核对源码支持的编译约束、原型连接与关键截图。

### T21 · 按功能模块排列 Page 1 白模

- write: Labs Design 的 Figma Page 1、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`、`docs/evidence/T21/`（排列与原型核对记录）。
- 范围为白模画板的分区、命名与物理位置。按产品功能和具体操作顺序组织页面，把评审资料和复用组件放在白模区外。
- 验收时核对所有产品画板均有清晰归属，分区与画板互不遮挡，并比对原型交互和演示起点。

### T22 · 阶段开发日志归档

- write: `docs/开发日志.md`、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`（交接及索引）、`README.md`（日志入口）。
- 任务为回顾 SpaceDesign 调研与资产整理、规格初始化、T19–T21 的设计决策和验证结果，记录截至归档日的工程状态及未决事项。
- 验收时核对资料版本、各轮画板数量、原型与离线编译证据、工程任务状态，并检查日志引用的本地文件和 Figma 节点。

### T23 · 产品逻辑重构与 Alpha 接入梳理

- write: `docs/10-product-logic.md`（新增）、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`、`docs/开发日志.md`、`docs/05-ia-and-pages.md`（页首指引）、`docs/evidence/T23/`，以及 Figma Page 1 新增分区「T23 · 产品逻辑重构」（不修改原有画板）。
- 范围：按负责人 12-01 决定重新梳理产品逻辑。画布做底层，功能发布到 Labs 应用中心作为前端代理，保留素材与风格。核对 node-canvas 的 Alpha 登录、项目绑定、Studio 编译与在线交接源码，以及 alphamate 平台文档中的 Web App、发布、前端项目接口。
- 验收：规格覆盖角色、Alpha 接入、发布链路、功能地图与审查意见；新画板与意见编号一一对应，画板不重叠、文字不截断；待确认决策与未验证假设单独列出。

### T24 · 账号与团队协作产品方案和白模

- write: Figma Page 1 的 T24 分区及 T23 共用侧栏、账号和任务入口，`docs/11-team-and-accounts.md`、`docs/10-product-logic.md`（团队入口）、`docs/09-agent-tasks.md`（本卡）、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T24/`。
- 只读核对 work-flow 的排期、项目与本地存储，以及 node-canvas 的 Alpha 账号会话。以 T23 应用中心为现行产品，设计账号恢复、成员权限、项目管理、任务指派、跨成员消息与排期同步。
- 验收：在 Figma 从现行应用进入团队，走通登录、邀请、项目创建、指派、成员反馈、排期变更和冲突处理。原型标注示例数据，规格区分已存在的源能力和待实施的共享服务。

### T25 · 原白模增补账号登录与项目排期

- write: Figma 原 57 张白模的项目、账号和通知入口，T24 草稿归档及其对 T23 的接线还原；`docs/05-ia-and-pages.md`、`docs/10-product-logic.md`、`docs/11-team-and-accounts.md`、`docs/09-agent-tasks.md`、`docs/STATUS.md`、`docs/开发日志.md`、`README.md` 与 `docs/evidence/T25/`。
- 负责人指定以原有白模为底稿。范围为 Alpha 登录与恢复、成员周月排期、新增和改期，以及其他协作事件的通知。T23 独立待审。
- 验收：原界面可以完成登录演示、周月切换、保存排期和通知已读/定位；现行入口不跳到 T23 或 T24。

### T26 · 独立工作日历与外部项目同步

- write: Figma Page 1 原应用壳上的独立标签和工作日历一期白模，`docs/05-ia-and-pages.md`、`docs/11-team-and-accounts.md`、`docs/09-agent-tasks.md`、`docs/STATUS.md`、`docs/开发日志.md` 及 `docs/evidence/T26/`。
- 首期只覆盖登录认证与外部项目排期同步。日历支持项目名称、链接、介绍、自选颜色、设计或会议类型、主次、成员提及与演示。
- 验收：从设计工作台切标签，通过登录进入日历，在格内新增或改期，选择成员后从对方日历核对同一安排，周会全屏模式直接打开对应原稿或网页。所有演示身份与同步结果明确标记为示例。

### T27 · 左侧导航置顶工作日历

- write: Figma Page 1 的主侧栏、画布节点库左栏、日历工作区与复用组件；`docs/05-ia-and-pages.md`、`docs/09-agent-tasks.md`、`docs/11-team-and-accounts.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T26/` 及 `docs/evidence/T27/`。
- 撤回顶栏的设计工作台与工作日历切换。在原左栏置顶「工作」，其下唯一入口为「工作日历」。周月历与成员选择留在日历内容区。
- 验收：核对所有原顶栏实例的移除、左侧入口的认证分支、选中态与间距，以及日历编辑、成员同步和全屏展示的原有路径。

### T28 · 工作分组收纳项目与任务

- write: Figma Page 1 主侧栏、画布左栏及相关页面选中态，`docs/05-ia-and-pages.md`、`docs/09-agent-tasks.md`、`docs/11-team-and-accounts.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T26/工作日历交互白模.html`、`docs/evidence/T28/`。
- 将原有「我的项目」「任务记录」移入置顶「工作」分组，排列在「工作日历」下方。核对所有共用左栏的顺序、跳转、选中态及后续分组间距。

### T29 · 当前产品白模逻辑走查

- write: Figma Page 1 现行产品画板的文案和原型交互，`docs/05-ia-and-pages.md`、`docs/09-agent-tasks.md`、`docs/11-team-and-accounts.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T26/工作日历交互白模.html` 及 `docs/evidence/T29/`。
- 检查当前产品画板的可达性、动作含义和返回上下文。以工作日历、项目任务、画布封装与使用为主线，直接修正明确的断点或重复操作。
- 验收：保留实际画面和走查记录，读回修正后的目标或状态，并复核原有导航和关键路径。
- 已完成。按「工作日历 → 成员视图 → 周会」「项目 → 任务 → 结果」「节点 → 发布 → 表单」复现，核对取消、返回、误触与重复新增，并复查既有网站交付分支。[走查步骤、结果及画面](evidence/T29/逻辑走查.md)

### T30 · 现行白模桌面应用首版

- write: `apps/desktop/`、`apps/server/`、`apps/renderer/`、`packages/capture/`、`packages/graph/`、`packages/render/`、`tests/`、根目录启动与构建配置、`README.md`、`docs/09-agent-tasks.md`、`docs/STATUS.md`、`docs/evidence/T30/`。
- 本卡由负责人要求按现行 Figma 开工。以 T20、T26–T29 为产品基线，串起本机画布、Studio 应用、日历和网站交付。旧 P0 网站迁移任务与待审方案继续保留。共享契约 `packages/schema/` 另行审批。
- 沿用架构已列的 Electron 43.2.0、React 19.3.1、Vite 7.3.8、TypeScript 5.9.3 与 Playwright 1.65.1，版本来自迁移源项目。Electron 和 Chromium 为原生运行体，生产桌面分发不包含开发依赖；Chrome 浏览器按需安装。端口按 03 §3 分配。
- 验收：`pnpm typecheck`、`pnpm test`、`pnpm test:browser`、`pnpm package:mac` 与 `pnpm test:desktop`。核对断线门禁、版本与运行入口、图像取色、日历本机保存、从白模到双宽校验和网站 ZIP。真实 Alpha 执行使用本人授权与工作流绑定，参与者视图当前使用本机排期，跨设备服务另行联调。交付证据见 [T30 验收记录](evidence/T30/验收.md)。

### T31 · 源项目能力迁移与正式界面

- write: `apps/renderer/src/`、`apps/renderer/public/`、`apps/server/`、`apps/desktop/`、`packages/graph/`、`packages/capture/`、`packages/render/`、`packages/modules/`、`tests/`、根目录构建配置、`README.md`、`docs/03-architecture.md`、`docs/05-ia-and-pages.md`、`docs/06-capability-gateway.md`、`docs/07-export-targets.md`、本卡、`docs/STATUS.md`、`docs/evidence/T31/`。
- 负责人要求按现行产品设计交付完整应用。分别迁入 sea-ai 的节点工作方式与实际运行能力、design-canvas 的网站设计编辑与生产能力，以及 web-to-figma 的页面结构、样式与素材捕获和 Figma 图层导出能力。正式视觉使用 Labs Design Figma 中的界面参考与组件/变量库，白模继续作为产品路径依据。
- 分工：视觉样式与资源、专业节点画布、网站画布与本机设计流程、捕获与 Figma 导出分别验收。三套源项目只读。公共 schema、Electron 安全参数和新增依赖仍需按手册审批。
- 验收：真实编辑、文件处理与离线成果必须可复现，外部服务分别记录已验证或缺少的授权。另记录正式界面与 Figma 参考对照、源文件迁移来源、启动和打包结果。
- 待批的源依赖：React Flow `@xyflow/react@12.11.6` 与传递包约 4 MB，用于原节点视图和交互；`@dnd-kit/core@6.3.1`、`@dnd-kit/sortable@10.0.0`、`@dnd-kit/utilities@3.2.2` 合计约 3 MB，用于原排序；Motion `14.14.0` 约 6 MB，用于原过渡；Three.js `0.180.0` 约 30 MB，用于原 3D 模块。等待期间复用现有依赖和已迁源代码。
- 可复现结果与剩余边界见 [T31 验收](evidence/T31/验收.md)。


### T32 · 网页优先与项目工作区

- write: `apps/renderer/`、`apps/server/`、网页版复用的授权协议 `apps/desktop/src/alpha/alpha-login.cjs`、`tests/`、根目录 `package.json`、`README.md`、`docs/05-ia-and-pages.md`、`docs/06-capability-gateway.md`、本卡、`docs/STATUS.md`、`docs/开发日志.md` 和 `docs/evidence/T32/`。
- 从源码启动本机网页版，首页进入项目与工作区，按正式模板组织项目、预览、新建与模板使用。核查原工作区各入口、浏览器账号授权、日历、捕获、画布、网站与下载。沿用现有依赖、端口和本机数据格式。
- 验收包括类型检查、单元与浏览器测试，以及在运行中的网页走查、截图与实际地址。桌面封装在网页版评审之后安排。
- 已完成网页与登录入口范围。21 个页面标题或空态、17 项单测和 7 项浏览器测试通过。真实官方授权请求返回 HTTP 403，账号和日历页均已呈现该状态。[实测记录](evidence/T32/网页版验收.md)


### T33 · 按 SpaceDesign 正式组件重做网页版

- write: `apps/renderer/src/`、`apps/renderer/public/`、`tests/`、`README.md`、本卡、`docs/05-ia-and-pages.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T33/`。
- 在网页版统一项目、应用库、画布与发布页的左侧导航。工作台及其两种画布通过左侧进入。验收当前项目、选中态、浏览器前进后退、封装返回和窄屏操作。
- 按负责人补充要求重做页面。依据四张可编辑母版、控件原件和实机对照，落实图库、详情、创建、并排文档与其他 Labs 页面，逐页检查并保留原有本机操作。
- 完成。6 组母版对照、23 页双屏宽走查、17 项单元测试、8 项浏览器测试通过。复验命令与截图见 [T33 验收](evidence/T33/验收.md)。

## 领取顺序建议

```
第一波: T12 → (T13, T14, T15, T04) 并行
第二波: T05 → (T01 → T02), (T06, T07), T16
第三波: T08 → (T09, T10, T11) → T17
持续:   T18
```

### T34 · 移除独立演示画布

- write: `apps/renderer/src/`、`tests/T33-components.browser.mjs`、`README.md`、本卡、`docs/05-ia-and-pages.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T34/`。
- 左侧只列专业工作台。品牌演示归入工作流模板，使用同一编辑器打开现有项目草稿；核查旧链接与交接返回、桌面及窄屏的侧栏。
- 通过类型检查、构建、17 项单测、8 项浏览器测试。运行中的网页版已核对设计分组三个入口、模板选择和旧链接跳转。[截图](evidence/T34/专业工作台.png)

### T35 · 删除侧栏当前项目切换器

- write: `apps/renderer/src/main.tsx`、`apps/renderer/src/Pages.tsx`、`apps/renderer/src/Studio.css`、`tests/T32-workspace.browser.mjs`、本卡、`docs/05-ia-and-pages.md`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T35/`。
- 清除侧栏切换器、弹层及专用样式，验证「工作 → 我的项目」选中项目后的文档和画布归属。
- 已完成。类型检查、构建及全部 8 项浏览器测试通过。[首页实拍](evidence/T35/项目与工作区.png)

### T36 · 全局界面统一、源项目依赖迁入与局域网共享排期

- write: `apps/renderer/src/`、`apps/server/src/team/`、`apps/server/src/server.mjs`、`packages/render/site.mjs`、`packages/modules/`（`signature/runtime/`、`compute-selector/`、`src/site-runtime.mjs`、`src/registry.mjs`、`build-runtime.mjs`）、`packages/schema/team-calendar.mjs`（负责人已同意，待审）、`package.json`、`pnpm-lock.yaml`、`tests/T36-*`、本卡、`docs/03`、`docs/04`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T36/`。
- 界面：新增 `system.css` 统一页面骨架（58 px 工具栏 + 26 px 内容边距）、面板、空态、状态标签与对话框；`Header` 改为工具栏组件；项目总览、交付页、节点库、网站工作台按 Figma 模板与组件重排。风格库与详情母版保持像素位置。
- 依赖（负责人 2026-12-02 批准）：`@xyflow/react@12.11.6`、`@dnd-kit/core@6.3.1`、`@dnd-kit/sortable@10.0.0`、`@dnd-kit/utilities@3.2.2`、`motion@14.14.0`、`three@0.180.0`，版本与源项目一致。体积：主脚本 985 kB / gzip 307 kB（原 605 kB / 178 kB，可后续按页面拆分）；`site-inside.js` 540 kB（只在含产品展示的站点按需加载）；`site-runtime.js` 383 kB。
- 迁入：专业工作台改用 React Flow；网站白模区块排序改用 dnd-kit + Motion；签名模块运行时与 3D 画廊（three）拷自 design-canvas，水合后挂载并随渲染与 ZIP 交付；渲染检查前把懒加载图片转为立即加载。
- 共享排期：团队中枢 4620–4625（已登记 03 §3），加入码换成员令牌，本机服务代理读写。
- 验收：类型检查、构建、19 项单测、10 项浏览器测试（9 通过，1 项需联网的捕获用例跳过）。[验收记录](evidence/T36/验收.md)

### T37 · 专业工作台直接使用原 node-canvas 画板

- write: `apps/node-canvas/`（新增，拷自源项目）、`apps/renderer/node-canvas.html`、`apps/renderer/src/main.tsx`、`apps/renderer/src/Canvas.tsx`、`apps/renderer/src/Workflow.tsx`、`apps/renderer/src/system.css`、`apps/server/src/node-canvas.mjs`、`apps/server/src/server.mjs`、`vite.config.mjs`、`package.json`、`pnpm-lock.yaml`、`tests/`、本卡、`docs/03`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T37/`。
- 负责人指示：「直接把原项目的画板模式搬进来」。Labs 内置的节点编辑器只保留给「工作流模板」（`#canvas?workflow=…`）及其本机 Studio 发布链路。
- 依赖（负责人 2026-12-02 批准）：`@resvg/resvg-js@2.6.2`，供原后台的 PNG 转 SVG 与人物合成。同日追加批准 `lucide-react@1.49.0`，简单页面（Studio）一并迁入。
- 凭证：负责人选定只读源项目 `server/.env`；`<数据目录>/node-canvas.env` 存在时优先。
- 验收：真实生成一次 M1 主视觉，25 秒返回 3 张候选并落盘到 Labs 数据目录；`T37-node-canvas.browser.mjs` 覆盖嵌入策略、代理、节点编辑与自动保存、无凭证提示。[验收记录](evidence/T37/验收.md)

### T38 · 专业工作台按最初构型改版并与 Labs 联动

- write: `apps/node-canvas/src/`（`App.jsx`、`Studio.jsx`、`studio.css`、`components/Palette.jsx`、`Inspector.jsx`、`SeaNode.jsx`、`Lightbox.jsx`、`PublishDialog.jsx`、`flow/registry.js`；新增 `labs-bridge.js`、`labs-theme.css`、`labs-templates.js`、`components/AssetPicker.jsx`）、`apps/renderer/src/`（`main.tsx`、`workspace.tsx`、`types.ts`、`VisualLibrary.tsx`、`Workflow.tsx`、`Pages.tsx`、`system.css`）、`apps/server/src/server.mjs`、`apps/server/src/node-canvas.mjs`、`vite.config.mjs`、`tests/`、本卡、`docs/04`、`docs/05`、`docs/STATUS.md`、`docs/开发日志.md`、`docs/evidence/T38/`。
- 负责人反馈：T37 只完成迁移，界面风格与 Labs 不搭、冗余信息多，需参考 Figma 最初构型并与 app 其他功能联动。
- 界面：工具栏（标题、项目与保存状态、模拟试跑、运行历史、更多、封装为应用）、常驻节点库（未接入能力收起）、节点属性（类型、执行方、当前项目绑定、端口、参数、最近输出）。去掉状态栏、语言切换、「工作室」入口、原子能力清单与原始 JSON 输出；颜色、按钮、节点卡换用 Labs 变量。
- 联动：草稿按 Labs 项目保存；真实执行登记「任务记录」，候选图作为任务结果待采用；节点可从「项目素材」选图，候选可「存入项目素材」；「灵感与模板 → 工作流模板」插入整条链；「应用库」即原 Studio，列出内置与画板发布的功能；「服务连接」选择 Alpha 项目。
- 验收：真实生成一次并完成任务结果入库与采用；`T37-node-canvas.browser.mjs` 改写为联动用例。[验收记录](evidence/T38/验收.md)

### T39 · 移除 Labs 内置节点编辑器及其发布链路

- write: `apps/renderer/src/`（删除 `Canvas.tsx`、`GraphEditor.tsx`、`GraphEditor.css`、`GraphDocument.ts`；改 `main.tsx`、`Workflow.tsx`、`Pages.tsx`、`VisualLibrary.tsx`、`types.ts`、`workspace.tsx`、`ui.tsx` 与样式）、`apps/server/src/server.mjs`、`apps/server/src/studio.mjs`、删除 `apps/server/src/alpha/{separation.js,vectorize.js,vector-result.mjs}`、删除 `packages/graph/`、`packages/render/colors.mjs`、`apps/desktop/build/package-mac.mjs`、`package.json`、`tests/`、本卡、`docs/04`、`docs/05`、`docs/STATUS.md`、`docs/开发日志.md`。
- 负责人 2026-12-02 决定移除。专业工作台（原画板）已覆盖编排、试跑、发布与 Alpha 在线交接。
- 移除：编辑器、封装为前端应用、交给 Alpha 搭建在线前端、应用版本记录、运行表单、旧应用库列表；接口 `/api/graphs/*`、`/api/studio`、`/api/runs`、`/api/handoff`、`/api/alpha/workflow-check`；本机 Studio 运行时；「服务连接」里只服务旧交接的「Alpha 项目编号」。
- 保留：旧地址 `#canvas?workflow=…`、`#canvas/presentation` 自动进入专业工作台；已有数据里的 `graphs`、`studio` 字段原样留在 `workspace.json`，不再读写；历史矢量素材的下载地址仍可用。
- 打包：桌面打包清单补入 `apps/node-canvas` 与 `packages/schema`（T37、T36 遗漏），去掉 `packages/graph`。桌面包本轮未重新打包验证。

### WC23 · 网站画布 AI 预览保护

- write: `apps/macos/Sources/LabsDesign/Website/WebsiteCanvasModel.swift`、`apps/macos/Sources/LabsDesign/Website/AgentUI/WebsiteAgentSession.swift`、`apps/macos/Tests/LabsDesignTests/Website/WC21/`、`apps/macos/build/`、本卡、`docs/STATUS.md`、`docs/evidence/WC23/`。
- 验收：整页生成与填写均阻止旧建议覆盖后续编辑，重新生成后可以采用并一步撤销。取消、重开项目后旧请求不影响新请求。运行 pnpm typecheck、原生网站测试与本机打包。

### WC24 · 网站画布全流程审查与改进提案

- write: 本卡、`docs/STATUS.md`、`docs/evidence/WC24/`。
- 验收：复测原生网站流程，解压检查真实流水线的测试产物，验证布局切换与多宽表现，按影响列出问题、方案及后续验收条件。仅审查，不改业务实现与契约。

### WC25 · 网站画布联动、设计与交付

- write: `apps/macos/Sources/LabsWebsiteCore/`、`apps/macos/Sources/LabsWebsiteRender/`、`apps/macos/Sources/LabsDesign/Website/`、`apps/macos/Tests/LabsWebsiteCoreTests/`、`apps/macos/Tests/LabsWebsiteRenderTests/`、`apps/macos/Tests/LabsDesignTests/Website/`、`apps/macos/build/`、本卡、`docs/22-website-canvas-migration.md`、`docs/STATUS.md`、`docs/evidence/WC25/`。
- 范围：依据 WC24 审查和用户确认，开放内容整块拖动，统一显示字段和链接，实时预览、设计方案、版本比较和交付验收。覆盖 docs/22 §7.4 原内容阶段禁拖规则。持久化字段扩展另待授权。
- 验收：pnpm typecheck、网站测试、Release、校验静态包与多宽截图。覆盖失效链接、切换布局、草稿预览不建版本、设计方案保留内容和一步撤销。
- 追加授权：用户批准兼容迁移原生草稿与快照的可选设计参数。write: `docs/04-data-model.md`。

### WC26 · 快速出设计稿

- write: `apps/macos/Sources/LabsDesign/Website/`、`apps/macos/Sources/LabsWebsiteRender/`、`apps/macos/Tests/LabsDesignTests/Website/WC26/`、`apps/macos/build/`、本卡、`docs/22-website-canvas-migration.md`、`docs/STATUS.md`、`docs/evidence/WC26/`。
- 用户要求进入设计后自动补全空白，忽略缺内容警告。验收覆盖后台补写、已有内容保护、撤销、离开和失败、缺项保存截图、交付校验。保留手动 AI 操作的预览确认。

### WC27 · 跨页面卡顿排查和恢复

- write: `apps/macos/Sources/LabsDesign/{App.swift,Shell.swift,UIStallMonitor.swift,Graph/CanvasPage.swift,Projects/,Website/}`、`apps/macos/Sources/LabsProjectStore/`、`apps/macos/Sources/LabsCalendarCore/Store/`、`apps/macos/Sources/LabsWebCapture/Store/`、`apps/macos/Tests/LabsDesignTests/Website/WC27/`、`apps/macos/build/`、本卡、`docs/STATUS.md`、`docs/evidence/WC27/`。
- 用户确认多个页面均有卡顿。排查共享存储等待、素材重复读取、窗口关闭回调和网站保存阻塞。仅输出本地停顿时长与页面类别。验收包括竞争锁释放与超时、临时窗口、取消保存、回归与打包。

### WC28 · 方案对比空白模态窗口

- write: `apps/macos/Sources/LabsDesign/Website/Design/`、`apps/macos/Tests/LabsDesignTests/Website/WC28/`、`apps/macos/build/`、本卡、`docs/STATUS.md`、`docs/evidence/WC28/`。
- 现场观察到主线程空闲、主窗上方有零面积窗口。验证从设计按钮打开比较、关闭、重新打开、采用和撤销。保留运行中用户进程与工作区。

### WC29 · 设计页发布弹窗

- write: `apps/macos/Sources/LabsDesign/Website/`、`apps/macos/Tests/LabsDesignTests/Website/{WC07,WC10,WC11,WC14,WC29}/`、`apps/macos/build/`、本卡、`docs/22-website-canvas-migration.md`、`docs/STATUS.md`、`docs/evidence/WC29/`。
- 将交付从独立阶段移到设计页「发布」弹窗。保留截图、双宽检查、ZIP 与历史。验收包含真实按钮打开、关闭、再次打开、未存版与可导出状态。

### WC30 · 网站画布自动适应窗口

- write: `apps/macos/Sources/LabsDesign/Website/Artboard/WebsiteArtboard.swift`、`apps/macos/Tests/LabsDesignTests/Website/WC30/`、`apps/macos/build/WC30/`、本卡、`docs/STATUS.md`、`docs/evidence/WC30/`。
- 进入白模和内容时按画板可用宽度适配。验证窗口尺寸变化、桌面与移动切换、手动缩放及恢复自动适配。
- 补充 write: `apps/macos/Tests/LabsDesignTests/Website/WC05/WC05SnapshotTests.swift`。自动适配后宽窗口插入线已超出固定截图采样带，按真实区块间隙检查。

### WC31 · 设计页 Pi 对话编辑

- write: `apps/macos/Sources/LabsDesign/Website/`、`apps/macos/Tests/LabsDesignTests/Website/WC31/`、`apps/macos/build/WC31/`、本卡、`docs/22-website-canvas-migration.md`、`docs/STATUS.md`、`docs/evidence/WC31/`。
- 设计右栏默认多轮对话，整页与选区联动，手动检查器可切换。通过本机 pi 产生受校验的页面修改，保留统一草稿、预览和撤销，验证隔离、取消、发布与旧流程。

### WC32 · 收紧 Pi 模型选择器与固定打包位置

- write: `apps/macos/Sources/LabsDesign/Website/Design/WebsiteChatSidebar.swift`、`apps/macos/Tests/LabsDesignTests/Website/WC31/`、`apps/macos/build/Labs Design.app`、本卡、`docs/STATUS.md`、`docs/evidence/WC32/`。
- 检查短模型名、超长名称和完整标识保留。按用户要求，本次及后续本地打包统一用 scripts/build-app.sh 覆盖 build/Labs Design.app，不再按任务号创建应用副本。
