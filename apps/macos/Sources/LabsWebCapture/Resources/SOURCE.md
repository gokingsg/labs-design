# LabsWebCapture 资源来源

本目录随应用分发，由 CP1、CP2、CP4 按 docs/23 填入。每加一个文件，在下表登记来源与改动。

| 文件 | 来源（只读） | 改动 |
|---|---|---|
| （待填）`scripts/dom-serializer.js` | `packages/capture/upstream/dom-serializer.cjs`（本仓库，已含 SVG 清理加固；上游为 web-to-figma `src/snapshot/dom-serializer.js`） | 去掉 `module.exports`，改为可经 `callAsyncJavaScript` 注入 |
| `scripts/capture-state.js` | `packages/capture/upstream/capture-state.cjs`；滚动预加载参考 web-to-figma `src/snapshot/screenshotter.js` | 拆分页面时钟与隔离世界脚本；改用 Web Animations API，新增分段截图辅助 |
| （待填）`figma-importer/` | `apps/renderer/public/figma-importer/` | 见 CP4 |
