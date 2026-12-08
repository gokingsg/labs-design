# 07 · 导出门禁与目标

> 原则:**没有渲染证据 = 不能导出**;导出记录必须可回溯到版本与 runId。
> 参考:design-canvas 的 `renderer.export`(双宽检查 + 预渲染 HTML)、web-to-figma 的插件协议、canvas-platform 的 PNG/PDF 重绘。

## 1. 统一接口

```ts
type ExportTargetId = 'website' | 'figma' | 'pngpdf' | 'ppt' | 'graph';

interface ExportTarget {
  id: ExportTargetId;
  supports(kind: ArtifactKind): boolean;
  // 导出前检查:不通过则抛 ExportGateError(含逐项原因)
  gate(artifact: Artifact, proofs: Proofs): void;
  run(artifact: Artifact, opts: ExportOptions): Promise<ExportRecord>;
  // 可选:导出后自检(如打开预渲染 HTML 截图)
  verify(record: ExportRecord): Promise<CheckItem[]>;
}
```

- 所有 target 共用 `ExportRecord`(04 §3.6),写入 `exports/` 与项目记录。
- `ExportGateError` 必须列出:缺哪个宽度的渲染、哪个区块检查失败、失败原因原文。

## 2. P0:网站代码(`website`)

| 项 | 规格 |
|---|---|
| 输入 | `Artifact(kind=website)` + `RenderProof(1440, 375)` |
| 门禁 | 两宽渲染存在;`inspect` 通过;无 `.wf-` 残留;无未登记外链资源 |
| 产物 | `exports/<project>-v<version>.zip`:`index.html`、`assets/`、`css/`、`preview-desktop.png`、`preview-mobile.png`、`manifest.json`(版本、runId、模型、检查项) |
| 预览 | 预渲染桌面 HTML 必须可离线打开(相对路径);不放任何连接外网的脚本 |
| 失败 | 422 + 原因;不写 ExportRecord 的 `ok` 状态,写 `failed` 并保留错误 |
| 验收 | 未渲染时按钮禁用;导出后解压可直接打开;记录可回溯 |

检查项(继承 design-canvas `inspect`):

1. Options 文案逐字出现在页面(去空白比较);
2. 无未写代码的区块;
3. 无运行时错误;
4. 无横向溢出;
5. 图片无加载失败;
6. 无 `.wf-` 类名残留。

## 3. P1:PNG / PDF(`pngpdf`)

- 输入:`Artifact(kind=image)` 或多画板(继承 canvas-platform 元素模型)。
- 门禁:画板尺寸与安全区检查通过;对比度 `brand.check` 无阻断项。
- 产物:PNG 1x/2x、PDF(每画板一页,RGB 位图;印刷需另走印前流程,UI 明示)。
- 说明:本地重绘,不经服务器;不宣称 CMYK 就绪。

## 4. P1:Figma 图层(`figma`)

- 输入:`Artifact(kind=figmatree)`,由 capture/设计产物转换而来。
- 通道:复用 web-to-figma 插件协议(`figma-plugin/manifest.json`、renderer-protocol),本地端口 9537–9546(仅 P1 启用,登记在 03 §3)。
- 门禁:目标文稿存在;字体可用性检查(导出前报告缺失字体,不静默替换)。
- 产物:当前 Figma 文件新增页面 + 图层树;ExportRecord 记录页面名/节点数/缺失字体。

### T31 交付的离线图层包

「网页捕获」已支持移动、桌面与双宽真实抓取。每份图层 ZIP 包含 `figma-import.json`、对应 PNG 快照、离线 Figma 插件及导入说明。图层文件保留文本、矢量、布局、字体、截图区域和按 SHA-256 归档的素材。插件打开目标文档后从文件读取，报告实际图层数、字体替换和布局偏差。此路径直接用本机服务打包，无额外桥接监听。[验收](evidence/T31/捕获与导出.md)

## 5. P2:PPT(`ppt`)

- 输入:`Artifact(kind=deck)`;生成链路继承 node-canvas 的 agent 设计版(结构套 + 主题 CSS)。
- 产物:离线 ZIP(HTML 播放版 + 说明 + 审查报告),**不是可编辑 PPTX**,UI 明示。

## 6. P2:节点框架(`graph`)

- 输入:`Artifact(kind=graph)`;输出"功能框架 JSON"(不携带正文/参考图/生成结果)。
- 用途:交给节点编辑器再编排;P0 不开放。

## 7. 失败语义与记录

| 状态 | 含义 | 处理 |
|---|---|---|
| `ok` | 导出成功且自检通过 | 记录文件、检查项 |
| `failed` | 门禁或执行失败 | 记录错误原文;不产生半成品文件 |
| 部分失败 | 多目标批量导出时 | 允许部分 ok,逐条记录 |

## 8. 安全

- 导出的 HTML 保持 CSP 说明:静态站点不带 sandbox(可独立部署),但应用内预览必须 sandbox。
- 不允许把用户密钥、项目内部路径写进导出产物。
- ZIP 内 `manifest.json` 只含版本、runId、模型名、检查摘要,不含 prompt 正文。
