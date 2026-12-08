# 来源

`src/`、`server/`、`shared/` 拷贝自只读源项目 `~/Codex/sea-ai-design-transformation/node-canvas`（仓库提交 3f1f222b，工作区当时有未提交改动，以拷贝时的文件为准），2026-12-02 由 T37 迁入。`server/.env` 未拷贝。

## 对源码的改动（只有以下几处）

| 文件 | 改动 |
|---|---|
| `src/flow/alphaClient.js` | 页面为 `/node-canvas.html` 时，`ALPHA_API` 指向 Labs 本机服务的 `/node-canvas` 代理。 |
| `src/flow/registry.js` | 能力数据 `sea-capability-data.js` 原在源仓库根目录，拷到 `vendor/` 并改为相对引用。 |
| `src/studio.css` | T38：紫色系颜色按明度映射到 Labs 中性色阶（脚本替换，未改结构）。 |
| `src/Studio.jsx` | T38：嵌入 Labs 时以「应用库」工具栏代替自身侧栏、语言切换与页脚。 |
| `src/App.jsx` | T38：工具栏按 Figma 专业画布构型重排（模拟试跑、运行历史、更多、封装为应用），去掉状态栏与语言切换；画板草稿按 Labs 项目分别保存；真实执行登记到 Labs 任务记录；接收 Labs 发来的模板插入。 |
| `src/components/Palette.jsx`、`Inspector.jsx` | T38：改写为常驻节点库与节点属性栏。 |
| `src/components/SeaNode.jsx`、`Lightbox.jsx`、`AssetPicker.jsx` | T38：从项目素材选图、存入项目素材。 |
| `src/labs-bridge.js`、`src/labs-theme.css` | T38 新增：Labs 联动与视觉层。 |
| `src/labs-entry.jsx`、`src/labs-embed.css` | 新增。替代源项目 `main.jsx`，挂载方式相同（`#canvas` 画板，其余为简单页面）；默认中文。 |

## 运行方式

- 前端：`apps/renderer/node-canvas.html` 作为第二个 Vite 页面构建，Labs「专业工作台」以同源 iframe 打开，样式与 Labs 互不影响。`#canvas` 为画板，`#studio` 等为简单页面。
- 后台：Labs 本机服务以子进程启动 `server/index.js`，监听 127.0.0.1 的 4598（占用时 4599，docs/03 §3）。浏览器只访问 Labs 的 `/node-canvas/api/*`，由 Labs 代理到子进程。
- 凭证：优先读 `<Labs 数据目录>/node-canvas.env`，没有时只读源项目 `server/.env`。历史与发布版本写入 `<Labs 数据目录>/node-canvas/`。
