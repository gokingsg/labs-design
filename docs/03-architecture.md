# 03 · 架构

## 1. 进程模型

```
┌─────────────────────────────────────────────────────────────┐
│ Electron 主进程 (apps/desktop)                               │
│  · 单实例锁 · 窗口/菜单 · 端口分配 · 生命周期 · 日志          │
│  · 启动/停止 node 服务子进程 · 健康检查 · 崩溃恢复            │
└───────────────┬─────────────────────────────────────────────┘
                │ fork (ELECTRON_RUN_AS_NODE=1)
┌───────────────▼─────────────────────────────────────────────┐
│ 本地 Node 服务 (apps/server)   http://127.0.0.1:<port>       │
│  · REST API(项目/阶段/设置/导出)                       │
│  · 项目存储(原子写、版本、锁)                              │
│  · 能力网关(06)                                            │
│  · 渲染/检查/导出引擎(packages/render)                      │
│  · MCP stdio 入口(--mcp,可选)                              │
└───────────────┬─────────────────────────────────────────────┘
                │ HTTP + SSE/WebSocket
┌───────────────▼─────────────────────────────────────────────┐
│ 渲染层 (apps/renderer, React+Vite)                           │
│  · 六段 IA(05)· 工作台三栏 · 捕获 · 设置                     │
│  · 通过 window.labs IPC 访问少量系统能力(打开目录/选择文件)  │
└─────────────────────────────────────────────────────────────┘
```

- **为什么服务独立进程**:Playwright/Chromium、esbuild 编译、文件系统批量操作都在服务侧;独立进程崩溃不拖垮窗口,也便于单测直接起 server。
- **渲染层不直接读盘**:一律走 HTTP API;只有"选择目录/打开 Finder/系统通知"走 IPC。
- **预览隔离**:设计预览与捕获原稿对照都在 sandbox iframe / 独立 BrowserWindow 中,CSP 见 §6。

## 2. 目录布局(目标)

```
Labs Design/
├── package.json                  # pnpm workspace 根
├── pnpm-workspace.yaml
├── apps/
│   ├── desktop/                  # Electron 主进程(+ 打包配置)
│   │   ├── src/main.ts           # 启动、窗口、端口、生命周期
│   │   ├── src/preload.ts        # contextBridge,最小暴露面
│   │   └── build/entitlements…   # 签名/公证配置
│   ├── server/                   # 本地服务(继承 design-canvas apps/server)
│   │   ├── src/main.ts           # 入口:读 env,startServer
│   │   ├── src/server.ts         # HTTP 路由
│   │   ├── src/services/         # 项目、存储、PI、导出、捕获
│   │   ├── src/gateway/          # 能力网关(06)
│   │   └── src/mcp.ts            # MCP stdio
│   └── renderer/                 # React 前端(继承 design-canvas apps/canvas)
│       └── src/pages/            # 六段页面(05)
├── packages/
│   ├── schema/                   # zod 数据契约(04)
│   ├── render/                   # esbuild 编译 + Playwright 渲染 + inspect
│   ├── modules/                  # 32 白模模块 + module-schematics
│   ├── capture/                  # 抓取引擎(继承 web-to-figma snapshot)
│   └── graph/                    # P2 空壳:类型 + 接口,不实现
├── docs/                         # 本规格库
└── tests/                        # 单元/浏览器/管线
```

## 3. 端口分配表(唯一来源)

| 用途 | 端口 | 归属 | 说明 |
|---|---|---|---|
| Labs 本地服务 | 4600(占用则 4601–4610 顺延) | desktop 分配,server 监听 | 仅 127.0.0.1 |
| 渲染层(开发模式) | 5173 | Vite | 生产不打 5173,窗口直接 load 服务地址 |
| 捕获桥接 | 9537–9546 | 原生 app「发送到 Figma」时启用，只监听 127.0.0.1，顺延取第一个空闲端口 | 与 web-to-figma 同段；插件按 appId 区分 |
| 原画板后台(T37，即源项目 node-canvas 的 alphamate 后台) | 4598(占用则 4599) | server 首次访问专业工作台时以子进程启动 | 仅 127.0.0.1；浏览器经 Labs `/node-canvas/api/*` 代理访问，Labs 关闭时一并结束 |
| 团队共享排期中枢(T36) | 4620(占用则 4621–4625 顺延) | server 进程内按需启动 | 用户点击「开启团队共享」后监听 0.0.0.0；拒绝带 Origin 的浏览器请求，只接受成员本机服务代理调用；停止共享即关闭 |

规则:启动时 **先 bind 再 load URL**;bind 失败按表顺延;全部失败报错退出。任何新端口必须改本表(详见 AGENTS.md 硬规则 8)。

## 4. 迁移映射(从三个源项目)

> 原则:拷贝 + 适配,不引用源项目路径,不把源项目变成 workspace 成员。

| 源路径 | 目标 | 方式 | 备注 |
|---|---|---|---|
| `design-canvas/packages/schema/src/*` | `packages/schema/src` | **拷贝并扩展** | 增加 `artifact.kind`、`styleCard`、`capture`、`exportRecord`、`graph` 占位 |
| `design-canvas/packages/render/src/*` | `packages/render/src` | **拷贝** | `createRenderer`、`compileSection`、`inspect`、`export`;保留 1440/375 门禁 |
| `design-canvas/packages/modules/*` | `packages/modules` | **拷贝** | 32 模块 + `module-schematics.tsx` |
| `design-canvas/apps/server/src/*` | `apps/server/src` | **拷贝 + 改造** | 去掉 web 专有部分;接入能力网关;保留项目锁/原子写/版本 |
| `design-canvas/apps/canvas/src/*` | `apps/renderer/src` | **拷贝 + 改造** | 三阶段工作台保留;新增六段壳(05) |
| `design-canvas/design-skills/*` | `packages/modules/skills/` | 拷贝 | 作为可选技能,默认关闭 |
| `web-to-figma/src/snapshot/*` | `packages/capture/src/*` | **拷贝 + 适配** | Puppeteer/Chromium 依赖进服务侧 |
| `web-to-figma/src/web-import/*` | `apps/server/src/services/capture/` | 适配 | 端口/存储改 Labs 目录 |
| `web-to-figma/src/figma/*` + `figma-plugin/*` | `packages/export-figma/` | **P1 拷贝** | 插件协议与 renderer 原样保留 |
| `web-to-figma/src/electron/*` | `apps/desktop/src/` | 参考 | 单实例/端口分配/清理序列 |
| `sea-ai/canvas-platform/sea-ai-gateway.js` | `docs/06` 设计参考 | **仅参考** | 重写为 TS 版网关 |
| `sea-ai/node-canvas/*` | `packages/graph/`(P2) | **仅类型/接口** | P0 只放空壳与 ADR |
| `sea-ai/desktop/*` | 参考 | 仅参考 | 公证/签名经验 |

## 5. 生命周期

1. `app.requestSingleInstanceLock()`;失败则聚焦已有窗口后退出。
2. 解析用户数据目录:`~/Library/Application Support/Labs Design/`(settings.json、projects/、captures/、exports/、logs/)。
3. 绑定端口 → fork 服务子进程(传 `LABS_DATA_ROOT` 等 env)→ 轮询 `/api/health`(超时 10 s)。
4. 创建窗口(1120×820,`titleBarStyle: hiddenInset`),load `http://127.0.0.1:<port>`。
5. 退出:先 `server.stop()`(带 8 s 超时)→ 释放端口 → 退出;未保存项目提示由渲染层负责。
6. 崩溃恢复:服务子进程退出时主进程重启一次(最多 3 次);仍失败弹"服务不可用"面板并给出日志路径。

## 6. 安全策略

| 项 | 规则 |
|---|---|
| 渲染进程 | `contextIsolation: true`、`nodeIntegration: false`、`sandbox: true`;preload 只暴露白名单方法 |
| 预览 | 设计预览与捕获原稿走 sandbox iframe + CSP 响应头(`sandbox allow-scripts; connect-src 'none'`);**不在 Node 侧执行生成代码** |
| 外部导航 | `will-navigate` 拦截非白名单 origin;`window.open` 一律 deny |
| 权限 | 不开摄像头/麦克风/自动化权限;辅助功能权限不请求 |
| 更新 | 不做"剥离 quarantine + 静默替换";如需更新,采用签名包 + 用户确认 |
| 网络 | 不做 ATS 类全局放开;AI Key 存 macOS Keychain,不落明文配置文件 |
| 日志 | 不记录 API Key、不记录完整 prompt 到磁盘(可记录摘要) |

## 7. 预留:节点编辑器(Graph)接入点

P0 必须冻结以下抽象,保证 P2 可插拔(详见 06 §6、04 §7):

1. **Artifact.kind** 枚举包含 `graph`,P0 不使用但 schema 保留。
2. **Generator 接口**:`{ id, kind, run(input, ctx): Promise<Artifact> }`;`LinearGenerator`(P0)与 `GraphGenerator`(P2)实现同一接口,工作台只依赖接口。
3. **能力网关**的 capability 组合语义(`node` 字段预留),使 P2 的节点执行 = 按图调用 capabilities。
4. **渲染层的 Workbench mode**:`mode: 'linear' | 'graph'`,P0 只渲染 linear,P2 加 graph 分支;`packages/graph` 在 P0 只有类型与空实现。

## 8. 可观测性

- 每个请求/能力调用带 `runId`;导出记录里保存 `runId`、版本、模型、耗时。
- 日志:`~/Library/Application Support/Labs Design/logs/<date>.jsonl`;按天滚动,保留 14 天。
- 诊断页(设置内):端口、服务健康、数据目录、最近 20 次导出与失败原因。

## 9. T31 的本地迁移方式

网站工作台将 design-canvas 的实际模块、变体、缩略图与浏览器站点运行时迁入 `packages/modules/`。服务端使用 React 渲染已登记的本地模块，浏览器检查生成物并为 ZIP 保存版本证据。站点预览在隔离的 HTML iframe 中，仅允许读取该产物对应的脚本、样式和素材，其余网络连接由响应策略阻止。Pi 子进程返回结构化内容建议。

专业画布将 sea-ai 的存档、端口与旁路语义接入 `packages/graph/`，并沿用 Alpha 桌面登录与运行适配。捕获采用 web-to-figma 的 DOM 与绘制状态采集代码，服务端离线打包图层重建插件。桌面端与本机服务沿用现有进程和端口分配。
