# Labs Design 整合方案(基于 SpaceDesign 逆向结论)

日期:2026-12-01 · 工作区:`~/Codex/Labs Design`
输入:SpaceDesign 逆向报告 + design-canvas / sea-ai-design-transformation / web-to-figma 三项目勘察

---

## 0. 结论先说

**方向认同,但"按 SpaceDesign 的页面组合三个项目"要修正一个前提**:三个项目不是三个待拼装的应用,而是**同一条流水线的三段**——

```
capture(抓取/参考) → structure(内容/白模) → generate(设计/代码/图层) → verify(渲染/检查) → export(多目标)
```

- **web-to-figma** = 只有 `capture → export(Figma)` 的短链
- **design-canvas** = 完整的 `capture → options → modules → design(code) → inspect → export(网站)` 长链
- **sea-ai** = 把 `generate` 换成"节点编排 + 多模态能力网关",导出扩展到 KV/PPT/物料,并补了品牌治理

所以 Labs Design 的正确姿势是:**SpaceDesign 的信息架构做外框 + design-canvas 做工作台内核 + web-to-figma 做捕获模块 + sea-ai 做高级编排/品牌治理层**。不是缝三个 UI,是把三类能力收进一个"项目—产物—导出"模型。

---

## 1. 三个项目的本质(勘察结论)

| | design-canvas | sea-ai(含 canvas-platform / node-canvas) | web-to-figma |
|---|---|---|---|
| 形态 | pnpm monorepo:React UI + Express server + render/schema/modules 包 | 多个独立原型:离线 HTML 画布、React Flow 节点画布、Electron 桌面包 | Electron 单窗口 + 本地服务 + Figma 插件 |
| 输入 | 新建项目/参考网页/参考文件 | Brief + 参考图 + 品牌 tokens | URL |
| 处理 | 三阶段(Modules→Options→Design),Pi 写 CSS+TSX,esbuild 编译,Playwright 渲染并 inspect(文案/溢出/图/`.wf-`残留) | 节点图执行:M1 生成 KV→M2 精修;五色色板;PPT 整套;alphamate 真实工作流 | Puppeteer 抓取:DOM 序列化 + 截图 + 资产 |
| 输出 | 真实可部署网站代码(1440/375 双宽校验) | PNG/PDF/KV 候选/PPT/在线前端框架 | Figma 图层(可编辑文字/图片/布局) |
| 成熟度 | 高:版本/快照/锁/导出/MCP 21 工具/测试 | 分散:部分真实、部分 mock,组件独立 | 高:已打包签名公证,单点但完整 |
| 可复用价值 | **工作台内核 + 渲染校验 + 导出把关** | **能力网关抽象 + 品牌底座 + 节点编排 + PPT** | **capture 引擎 + Figma 导入协议** |

## 2. SpaceDesign 哪些该借、哪些别借

**借**:四段式信息架构(Featured / MyStyles / Create / Docs)、StyleCard 概念、捕获浮层、Agent/MCP 面板、设置分 tab、"AI Key + 模型选择"的配置方式、中文设计规则库的组织方式。

**别借**:SwiftUI 原生壳(三项目都是 Web/Electron,重写成本不可接受);License/激活服务与 Paywall(内部 Labs 工具不需要);自动更新器去隔离(`xattr -dr com.apple.quarantine`)与 ATS 全局放开;35 MB 单二进制不可扩展的打包方式。

## 3. Labs Design 页面地图(在 SpaceDesign 骨架上重排)

侧栏六段,尽量用"动词"命名,与流水线对齐:

| 页面 | 对应 SpaceDesign | 内容 | 来源项目 |
|---|---|---|---|
| **Inspirations** 灵感 | Featured | 远程 feed + 模板/白模缩略图 + 一键"用它起项目" | design-canvas `ModuleLibrary`/`DesignPresets` + SpaceDesign feed |
| **Styles** 风格 | MyStyles | StyleCard = 色板 + 字体 + 规则阈值 + 预览;品牌底座(五色板/安全区/对比度) | canvas-platform `sea-brand-tokens` + design-canvas `designPreferences`/tokens |
| **Capture** 捕获 | (SpaceDesign 无独立页) | 输入 URL → 原稿对照 / 白模导入 / 素材 & 风格提取 | web-to-figma `snapshot/*` + design-canvas `WebCapturePanel` |
| **Workbench** 工作台 | Create | 两种模式:**线性**(Modules→Options→Design)与**节点**(React Flow)切换 | design-canvas 三阶段 + node-canvas |
| **Docs** 文档 | Docs | PRD / DESIGN.md / 能力图谱 / Use Case;可推送(飞书) | design-canvas design 说明 + sea-ai 页面资产 |
| **Agents** 智能体 | AgentsWindow/MCP | MCP 工具面、Agent 连接状态、会话日志 | design-canvas 21 tools + SpaceDesign `MCPAgentMonitor` |
| **Export** 导出中心 | (SpaceDesign 无) | 网站代码 / Figma 图层 / PNG·PDF / PPT | 三者导出器统一 |
| **Settings** | Settings(7 tab) | 模型与 Key、浏览器、端口、推送 | 三项目各配置合并 |

工作台内部布局沿用 design-canvas 已验证的三栏:**顶栏(项目/阶段)→ 左栏(工具/模块/参考)→ 主画布(白模/设计预览)→ 右栏(Pi 对话/检查报告)**。

## 4. 统一内核(先定这三件事,否则会拼成三套 UI)

1. **数据模型**:`Project → Content(Options) → Artifact(Design/FigmaTree/Deck) → ExportRecord`。Artifact 用 `kind` 区分(website/figma/deck/image),各自有 schema,但共享版本/快照/锁语义(design-canvas 已有 pipeline schema,可扩展)。
2. **能力网关**:照抄 `SEA_AI.call()` 的思路——`SEA_AI.call(capability, payload) → { ok, capability, provider, at, durationMs, data, notes }`,把"生成/精修/校验/提取"全部做成 capability,provider 可为 alphamate、Pi、本地 mock;保持"不把 mock 冒充模型输出"的诚实标注。
3. **导出器**:统一 `ExportTarget = website | figma | png-pdf | ppt`,每个 target 自己实现"从 Artifact → 目标格式 + 校验"。website 用 design-canvas 的 render/inspect;figma 用 web-to-figma 的插件协议;deck 用 node-canvas 的 PPT 链路。

## 5. 实施路线(建议)

- **P0(1–2 周)**:Electron 壳(复用 web-to-figma 的签名/公证/端口经验)+ design-canvas 前端套上六段侧栏 + Capture 页接入 web-to-figma 抓取;导出先只做"网站代码"。
- **P1(2–3 周)**:Styles 统一品牌底座(五色板 + tokens + 规则检查),Figma 导出接 web-to-figma 插件;Artifact/ExportRecord 落库。
- **P2(3–4 周)**:节点模式(node-canvas + alphamate 网关)、Docs 推送、Agents/MCP 面板、设置合并。

## 6. 风险与取舍

- **数据模型不兼容**是最大风险:design version ≠ figma layer tree ≠ workflow graph。P0 必须先把三张表定死,否则后期返工。
- **预览形态不同**:网站=浏览器渲染、Figma=图层树、PPT=页面帧 → 需要统一"Artifact Canvas"抽象,否则每接一种导出就多一套预览。
- **端口/进程**:design-canvas server 4317/UI 5173、web-to-figma 9537–9546、alphamate 4598 —— 需要一张端口分配表,Electron 内统一拉起与健康检查。
- **范围膨胀**:三合一天然想做成"全能工具"。建议 Labs Design 对外只讲一句话:"从网页/参考到可交付设计资产(网站/Figma/PPT)",其余能力作为导出目标而非主叙事。
