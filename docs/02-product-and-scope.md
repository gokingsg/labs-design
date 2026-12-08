# 02 · 产品定位与范围

## 1. 一句话定位

**Labs Design 是以节点画布为核心的设计工具。** 创作者把由 Alpha Intelligence 执行的能力编排为工作流，封装成可独立运行的前端。使用者在应用内提交材料、作出选择并取得成果。现行产品层级见 [05 §5](05-ia-and-pages.md#5-专业画布应用发布与使用端)。

以下 P0–P2 是既有工程迁移范围。网站专项的交付目标为可运行的网站代码，过程沉淀可复用的风格、白模、素材与校验记录。节点画布工程实施需另行排期。

## 2. 用户与场景

| 角色 | 场景 | 期望 |
|---|---|---|
| Labs 设计师 | 拿到 HR/业务需求,要做落地页/活动页 | 30 分钟内从白模到可交付代码;风格可复用自己的库 |
| Labs 前端 | 接收设计产物 | 拿到结构清晰、可维护的代码,而不是截图 |
| Labs 负责人 | 评审 | 一处看到:需求、设计、渲染证据、导出记录 |

## 3. MVP 范围(P0,必须做)

一条完整竖切:

```
新建项目 → (可选)输入 URL 捕获原稿 → 白模(Modules) → 内容(Options,Agent 填充)
        → 设计(Design,Agent 写 CSS+TSX) → 渲染校验(1440/375) → 导出网站代码(ZIP)
```

必须包含的页面:`Inspirations`(可先静态)、`Styles`(只读浏览)、`Capture`(URL→白模导入)、`Workbench`(三阶段)、`Docs`(设计说明/导出记录)、`Settings`(模型 Key、浏览器、数据目录)。

## 4. Non-goals(明确不做)

| 项 | 原因 |
|---|---|
| License 激活 / 付费墙 / 试用 | 内部工具,无商业校验(不复制 SpaceDesign 的体系) |
| 对外 Web 服务、多租户、公网部署 | 当前形态是内部 Electron 单机工具 |
| Figma 内编辑 / 双向同步 | P1 只做"导出到 Figma 图层",不在 Figma 里编辑 |
| 节点编辑器(P2) | 后置交付,但接口在 P0 预留(见 03 §7、06 §6) |
| 移动端 / iPad | 桌面优先 |
| 自训练模型 / 自建推理 | 走本机 Agent 或云端 API |
| 自动更新(去隔离替换) | 安全红线;手动换包或签名更新器,另议 |

## 5. 成功标准(P0 验收口径)

1. **端到端**:一句中文需求 + 一个参考 URL,在 30 分钟内产出通过 `inspect` 的网站代码(含 1440/375 双宽渲染截图)。
2. **可复现**:同一项目、同一模型配置,重跑生成的版本可版本对比;导出记录可追溯到具体版本与渲染证据。
3. **安全**:预览页在 sandbox 中执行,主进程不执行任何生成代码;无未登记端口;无 mock 未标注。
4. **可交接**:任一 agent 按 `docs/09` 的任务卡能在不读源码的前提下知道要改什么、验收是什么。

## 6. 范围边界图

```
                         P0            P1             P2
capture(URL/参考)        ● 基础抓取     ● 多页/素材增强
structure(白模)          ● 32 模块      ● 自定义模块
content(Options)        ● Agent 填充   ● 多来源引用
generate(设计代码)       ● CSS+TSX      ● three.js 技能
verify(渲染检查)         ● 双宽+6 项检查 ● 视觉回归
export 网站              ● ZIP          ● 部署预览
export Figma             —              ● 插件导入
export PNG/PDF           —              ● 多画板
export PPT               —              —              ● 链路接入
节点编排(Graph)         —              —              ● React Flow
```

## 7. 术语表(全仓库统一)

| 术语 | 含义 | 对应源项目概念 |
|---|---|---|
| Project | 一个设计项目,磁盘上一个目录 | design-canvas `Project` |
| Wireframe / 白模 | 由模块拼出的结构稿 | `wireframe` |
| Content / Options | 每个区块的文案等实参 | `contentVersion` |
| Artifact / 产物 | 一次生成的设计结果(website / figmatree / deck / image / graph) | design-canvas `designVersion`(扩展) |
| StyleCard / 风格卡 | 色板+字体+规则+预览的可复用风格 | SpaceDesign `StyleCard` + canvas-platform 品牌底座 |
| Capture / 捕获 | 对网页的结构+样式+素材快照 | web-to-figma `captures` + design-canvas `web-capture` |
| Capability / 能力 | 网关里可调用的一项操作(如 `generate.design`) | sea-ai `SEA_AI.call(capability)` |
| Provider | 能力的实现方(local / pi / alphamate / mock) | sea-ai provider 路由 |
| ExportRecord / 导出记录 | 一次导出的产物、版本、校验结果 | 新增 |

## 8. 已拍板决策(变更需负责人确认)

| 编号 | 决策 | 日期 |
|---|---|---|
| D1 | 形态为内部 Electron 工作台 | 2026-12-01 |
| D2 | MVP 先做"网页→网站代码",复用 design-canvas | 2026-12-01 |
| D3 | 节点编辑器 P2,但架构 P0 预留 | 2026-12-01 |
| D4 | 借鉴 SpaceDesign 的 IA,不复制其原生壳/商业/更新体系 | 2026-12-01 |
| D5 | UI 中文、无 emoji、mock 必须标注 | 2026-12-01 |
