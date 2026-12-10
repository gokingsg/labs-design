# 21 · 工作日历原生实现与 Google 日历同步

2026-12-10 起草。依据：用户的 work-flow（TeamFlow）项目、docs/11 工作日历一期、网页版 `apps/renderer/src/Calendar.tsx` 与 `apps/server/src/server.mjs` 的排期接口、Alpha 平台接口实测。

## 1. 要做的是什么

TeamFlow 的目标是替代团队在 Figma 里手工维护的设计师月历（`work-flow/sample/figma.png`）：每个人的设计工作和会议落在同一条时间线上，周会时一起看。参考图里实心条是设计工作，描边条是会议（带时长）。

| 来源 | 已有 | 原生要继承 |
|---|---|---|
| work-flow | 周/月历，跨天连续时间条与跨周分段，拖空白新建、拖条改期、拖两端改起止、上下拖排序（`order` 权重，新建沉底），一行放不下折叠为「+N」并手动展开，项目色驱动条色，团队首页忙碌度 | 时间条布局、四种拖拽、排序、「+N」展开的算法与手感 |
| docs/11 与网页版 | 外部项目链接（Figma 画板或网页）、主排/次排、主责/参与、@成员、会议时间段、详情、周会全屏、Alpha 登录、局域网团队共享 | 字段、校验、文案、权限（只有主责人能改） |
| 原生现状 | `CalendarPage` 只是示例周历骨架 | 全部重做 |

**已定的取舍**（与 docs/11 一致，和 work-flow 不同处）：周历从**周一**开始；不显示按任务数估算的忙碌度（docs/11「未采集工时的情况下不计算利用率」），团队首页等团队数据就绪后再议。

## 2. Google 日历：实测结论（2026-12-10）

Labs 登录拿到的是 `ai.insea.io` 的 `session` cookie（SeaAuth），里面没有 Google 令牌，不能直接调 Google API。但 Alpha 平台在服务端托管用户的 Google 授权，用同一个 `session` 可以访问。以 app 存在 Keychain 的会话只读实测：

| 接口 | 结果 |
|---|---|
| `GET /webapi/profile` | 200，会话有效 |
| `GET /webapi/auth/connections` | 200，`userOAuths` 为空：该账号尚未在 Alpha 连接 Google |
| `GET /webapi/auth/connection?provider=google` | 404 `NOT_FOUND`（未连接时的预期） |
| `GET /webapi/event-trigger-provider/google/calendars` | 400 `Google account not connected`（未连接时的预期） |
| `GET /webapi/event-trigger-provider` | 200；Google Calendar 事件所需范围为 `calendar.events.readonly` 与 `calendar.calendarlist.readonly` |

补授权入口：浏览器打开 `https://ai.insea.io/userauth/launch?provider=google&grant_type=2&scopes=<空格分隔、URL 编码>&show_close=true`，再轮询 `GET /webapi/auth/connection?provider=google`，直到 `userOAuth.scopes` 含所需范围（alphamate `scripts/add-scopes.sh` 的做法）。

**读取日程本身**没有直接的 REST 接口，经 Alpha 工作流读取。

### 2.1 授权与日程读取验证（2026-12-10 下午，用户授权后）

- 用户在浏览器完成补授权后，`/webapi/auth/connection?provider=google` 返回 200（`org: sea`，含两项日历只读范围）；`/webapi/event-trigger-provider/google/calendars` 用 Alpha 会话直接返回 18 个日历：本人主日历、共享日历（reader/owner）、假期日历，以及同事与会议室（`freeBusyReader`，以后可做成员忙闲）。
- 测试工作流 31290（用户个人空间，未发布，schema 见 `docs/evidence/K4-spike/workflow-31290.json`）：开始（`time_min` / `time_max` / `calendar_id` / `time_zone`）→ Google 授权（运行者本人授权，`calendar.events.readonly`）→ HTTP 调 `events.list`（`singleEvents=true`、`orderBy=startTime`、`timeZone`）→ 代码节点精简为 `ExternalCalendarEvent` 同名字段并过滤「工作地点」类日程 → 结束（`events`、`count`、`error`）。
- 试跑两次：本周 12 条、两周 13 条（过滤后），全天、定时、跨天解析正确，`responseStatus` 取本人回复。首次运行触发 `auth.consent.required`（试跑脚本自动同意），之后正常完成。
- **令牌注意**：试跑的 SSE 里，授权节点的 `node.completed` 带出了 Google 访问令牌。现有账号运行路径（`/webapi/app/workflows/<id>/run/<version>?webapp=true&sse=true`）同样推送 `node.completed`（`PresentationStream` 依赖它），因此 K4 客户端必须：只读取 `workflow.completed` 与 `auth.*`，丢弃其它帧；不打印、不落盘原始 SSE；不写入画布运行记录。
- 应用内目前没有处理 `auth.consent.required` 的代码，K4 需要补：向用户说明后由用户确认，再 `POST /webapi/auth/consent`。
- 正式使用前须把工作流发布到 Labs 用户都能运行的团队项目（发布前另行征得负责人同意）。
- **规格修正（2026-12-10 实机）**：Alpha 的同意按次放行——`auth.consent.required` 后服务端保持连接、最多等 `timeout`（300 s）；`POST /webapi/auth/consent` 只放行正在等待的那次运行。要让以后的运行不再询问，须带 `autoApprove: true`（Alpha 网站同意框默认勾选的「以后自动允许」）；此后运行推 `auth.consent` 通知并继续，不是终止帧。客户端已按此修正（`e3d4eaf`）：面板提供「以后自动允许」勾选（默认开），`auth.consent` 不再中断运行。
- 生产工作流：项目 4076 的 31291「工作日历 · Google 日程读取」，已发布 1.0，Web 应用仅限项目成员。

## 3. 契约（K0，集成负责人，已完成）

- 新 target `LabsCalendarCore`（只用 Foundation，`apps/macos/Sources/LabsCalendarCore/Contracts.swift`）：`CalendarDay`（整数天坐标、周一开周）、`CalendarItem`（与网页版 JSON 键一致，原生新增可选 `order`）、`CalendarValidation`（移植 `eventPatch`）、`CalendarRepository` 协议、`InMemoryCalendarRepository`（只用于测试与预览）、`CalendarOrdering`、`ExternalCalendarEvent`（Google 日程，只读）。
- 应用入口 `apps/macos/Sources/LabsDesign/Calendar/CalendarServices.swift`：`repository`（生产存储，K1 合入后接线）、`owner`（Alpha 资料名或「本机用户」）、`externalEvents`（K4 合入前为空）。
- 依赖方向检查已加入 `apps/macos/scripts/test-all.sh`。数据文件见 docs/04 §13。

## 4. 任务拆分

| 卡 | 内容 | 写作用域 | 顺序 |
|---|---|---|---|
| K1 | 文件存储、旧网页排期只读导入、变更通知 | `LabsCalendarCore/Store/**` | 第 6 批，并行 |
| K2 | 周历与月历页面：布局引擎、时间条、四种拖拽、「+N」展开、编辑与详情 | `LabsCalendarCore/Layout/**`、`LabsDesign/Calendar/`（除 `Presentation/` 与 `CalendarServices.swift`）、`Pages.swift` 删除旧 `CalendarPage` | 第 6 批，并行 |
| K3 | 周会全屏演示 | `LabsDesign/Calendar/Presentation/**` | 第 6 批，并行 |
| K4 | Google 连接与日程导入（设置页连接状态、补授权、日历选择、拉取与缓存、会议条显示） | 待验证后定 | 第 7 批 |
| K5 | 跨设备团队共享（替代 Node 团队中枢） | 待负责人定服务宿主 | 未排期 |

集成负责人：接线 `CalendarServices.repository`、K2 的「周会演示」按钮接 K3、合并后全量测试与打包、验收。

## 5. 验收（整体）

1. 新建、拖动改期、拉伸、纵向排序、编辑、删除在周历和月历都可用，重启 app 后保留。
2. 同一台机器两个窗口（或两个进程）打开日历，一边修改另一边自动刷新。
3. 非主责人的排期只能查看详情、打开原稿，不能拖动或编辑。
4. 周会全屏：每条排期出现一次，主排优先、同组按日期，能打开原稿，退出回到原视图。
5. 旧网页版 `workspace.json` 的 `events` 首次进入时导入一次，原文件不改。
6. 全量测试通过、零警告；页面只用 `Labs` 令牌，无 emoji，无未标注的示例数据。

## 2026-12-10 负责人调整（原生日历）

- 原稿链接选填；点时间条先出预览，预览底部固定「关闭 + 编辑」（只读排期只有「关闭」），链接在内容区点击跳转。
- 去掉主排/次排选择，改为优先级 P0–P3（新增可选字段 `level`，见 docs/04 §13）。时间条右端显示椭圆标签，配色跟随时间条（实心条用条上字色的浅底，描边条用条色作底）；周会演示按优先级、再按日期排序。
- 会议只记时长、不记开始时间（新增可选字段 `minutes`），编辑页只有时长滑块（半小时一档，最长 8 小时）；时间条右侧显示时长。Google 日程仍显示开始时间与时长。
