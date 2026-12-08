# Labs Design

## 打开网页版

在项目根目录运行以下命令，使用 Node.js 22.19 及以上和项目指定的 pnpm。首次安装依赖后，日常只需运行 `pnpm start`。

```sh
pnpm install --frozen-lockfile
pnpm start
```

打开终端显示的本机地址，通常为 [http://127.0.0.1:4600/](http://127.0.0.1:4600/)。同一端口已被占用时，服务会在已登记的 4600–4610 范围内顺延。首页是「项目与工作区」。可以创建空白项目，从四个正式模板开始，或搜索已有项目继续设计。左侧「工作」依次是工作日历、我的项目、任务记录。左栏「设计 → 专业工作台」直接打开节点编辑器。品牌演示可从「灵感与模板 → 工作流模板」打开。模板新建进入独立的 `/#new-project` 页面。

| 入口 | 可以完成的工作 |
|---|---|
| 工作日历 | 登记外部项目、Figma 链接与介绍，编辑颜色、设计或会议类型、主次和参与者，切换周历、月历和成员视角，全屏演示中可打开原稿。同一台电脑上的窗口共用本机排期。 |
| 专业工作台与应用库 | 导入并编辑 sea-ai 节点图，试跑本机节点，封装 Studio 版本并从表单运行。Alpha 节点需要账号有权访问已发布的工作流。品牌演示工作流可下载前端框架与搭建说明。 |
| 风格、网站与交付 | 浏览 50 套原始风格和 27 个参考网站，编排 34 个网站模块，从内容编辑进入双宽预览、版本恢复与离线网站导出。 |
| 捕获、素材与文档 | 抓取公开网页的结构和素材，生成自带 Figma 导入插件的图层包，维护项目素材、设计说明及交付记录。 |

「我的账号」与工作日历都可发起 Alpha 官方授权。网页服务运行期间保存会话，重启后需重新授权。本地数据默认保存在 `~/Library/Application Support/Labs Design Browser`。开发热更新运行 `pnpm dev`，使用单独的开发数据目录。捕获、取色和网站渲染使用 Playwright Chromium 或系统 Chrome，浏览器设置中也可指定可执行文件。缺少 Chromium 时运行 `pnpm browser:install`。

本轮以网页源码为评审版本。历史桌面打包和工程方案见 T30、T31。在线模型实际返回、Figma 桌面文件内导入和跨设备团队共享另行验收。[正式组件与网页对照](docs/evidence/T33/验收.md) · [网页版验收](docs/evidence/T32/网页版验收.md) · [开发日志](docs/开发日志.md)

## 原生壳(demo,2026-12-02)

SwiftUI 原生外壳已可运行,用于评审界面层级与统一 UI 风格:

```sh
cd apps/macos
./scripts/build-app.sh      # 产出 build/Labs Design.app
open "build/Labs Design.app"
./scripts/snapshot.sh       # 逐页离屏截图到 docs/evidence/E1-shell/
```

覆盖:窗口/侧栏/工具栏、设计令牌与组件库、我的项目(读真实 workspace.json)、项目详情、文档、素材、风格、灵感、日历、任务、账号、界面规范、设置窗口骨架。截图与边界见 [E1 说明](docs/evidence/E1-shell/说明.md)。

## 文档地图(按阅读顺序)

| 文档 | 内容 | 读者 |
|---|---|---|
| [AGENTS.md](AGENTS.md) | agent 作业手册:必读顺序、硬规则、写作用域、验收协议 | 所有 agent |
| [docs/01-reverse-engineering-space-design.md](docs/01-reverse-engineering-space-design.md) | SpaceDesign 逆向成果(证据锚定)+ 对 Labs Design 的取舍 | 所有人 |
| [docs/02-product-and-scope.md](docs/02-product-and-scope.md) | 产品定位、MVP 范围、Non-goals、成功标准、术语 | 所有人 |
| [docs/03-architecture.md](docs/03-architecture.md) | 进程模型、端口、目录布局、迁移映射、安全策略、预留接口 | 实现 agent |
| [docs/04-data-model.md](docs/04-data-model.md) | Project/Content/Artifact/Export/StyleCard/Capture 数据契约与不变量 | 实现 agent |
| [docs/05-ia-and-pages.md](docs/05-ia-and-pages.md) | 原白模的页面地图、节点画布与应用主线、登录和项目排期入口 | 产品与前端 |
| [docs/06-capability-gateway.md](docs/06-capability-gateway.md) | 统一能力网关:信封、registry、provider、诚实标注 | 后端 agent |
| [docs/07-export-targets.md](docs/07-export-targets.md) | 导出门禁:P0 网站 / P1 Figma·PDF / P2 PPT·Graph | 后端 agent |
| [docs/08-roadmap.md](docs/08-roadmap.md) | P0/P1/P2 里程碑、交付物、验收 | 负责人 |
| [docs/09-agent-tasks.md](docs/09-agent-tasks.md) | 可并行领取的任务卡(写作用域 + 依赖 + 验收) | 所有 agent |
| [docs/10-product-logic.md](docs/10-product-logic.md) | 独立待审的 T23 产品逻辑与 Alpha 接入提案 | 所有人 |
| [docs/11-team-and-accounts.md](docs/11-team-and-accounts.md) | 原白模上的 Alpha 登录、项目周月排期与通知交互，附 T24 历史稿 | 产品与前端 |
| [docs/12-swiftui-rewrite.md](docs/12-swiftui-rewrite.md) | **SwiftUI 改写方案**：原生外壳 + 侧车 + WKWebView 承载画布；页面层级、组件映射、设计令牌、分阶段 | 所有人 |
| [docs/13-swiftui-tasks.md](docs/13-swiftui-tasks.md) | 混合架构任务卡 S01–S14(已作废,历史参考) | 历史 |
| [docs/14-pure-swift-plan.md](docs/14-pure-swift-plan.md) | **纯 Swift 实施方案**:边界、JS 资产盘点、画布/抓取/渲染详设、工期与取舍 | 所有人 |
| [docs/15-pure-swift-tasks.md](docs/15-pure-swift-tasks.md) | 纯 Swift 任务卡 X01–X21 | Swift lane |
| [docs/16-space-design-ui-motion.md](docs/16-space-design-ui-motion.md) | RE 能还原的 UI/动效边界、组件组合证据、动效令牌与落地 | 设计与前端 |
| [docs/17-spacedesign-pixel-baseline.md](docs/17-spacedesign-pixel-baseline.md) | 实机像素基线:尺寸/配色测量、差异修正、组件动效目录 | 设计与前端 |
| [docs/18-spacedesign-page-map.md](docs/18-spacedesign-page-map.md) | 页面地图(17 项侧栏遍历)、实测规格、已采纳改动 | 设计与前端 |
| [apps/macos/开发日志.md](apps/macos/开发日志.md) | Swift 原生壳开发日志(决策、实现、修复、实测、证据) | Swift lane |
| [docs/STATUS.md](docs/STATUS.md) | 进度看板,agent 完成任务后必须更新 | 所有 agent |

## 关键决策(已由负责人拍板)

1. **形态**:内部 Labs 团队使用的 Electron 工作台(非对外 Web 服务)。
2. **MVP**:先做"网页 → 网站代码"(复用 design-canvas 现成能力)。
3. **节点编辑器**:P2 交付,但**架构必须在 P0 就预留**(见 03 §7、06 §6)。
4. **设计来源**:借鉴 SpaceDesign 的信息架构与交互骨架,不抄其 SwiftUI 原生壳、License/Paywall、更新器与 ATS 策略。
5. **2026-12-02 改写决定(已修订)**:应用改为**纯 Swift 架构**,仅服务 macOS 上的设计师。不再保留 Electron/Node 侧车;全部界面与逻辑原生,已写为 Swift(存储、Alpha、团队、Figma 桥、画布、抓取);WKWebView 仅作 HTML 渲染器(预览生成的设计/抓取网页),不承载应用界面。详见 docs/14、docs/15。网页版冻结为回归基准。

## 一句话架构

```
Electron 壳(main) ── 本地 Node 服务(继承 design-canvas apps/server) ── React 渲染层(继承 apps/canvas)
      │                                   │
      │                                   ├─ packages/schema(数据契约)
      │                                   ├─ packages/render(esbuild 编译 + Playwright 渲染 + inspect)
      │                                   ├─ packages/modules(白模模块库)
      │                                   └─ capture 引擎(继承 web-to-figma snapshot)
      └─ 端口分配 / 单实例 / 用户数据目录 / 日志 / 健康检查
```

## 仓库边界

- 本仓库只放 Labs Design 自己的代码与文档;**三个源项目不修改、不挪动**,以"拷贝 + 适配"方式迁入(映射见 03 §4)。
- 逆向对象 `/Applications/SpaceDesign.app` 只读,任何情况下不修改、不重新签名。
