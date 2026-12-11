# LabsWebCapture 资源来源

本目录随应用分发，由 CP1、CP2、CP4 按 docs/23 填入（均已登记）。每加一个文件，在下表登记来源与改动。

| 文件 | 来源（只读） | 改动 |
|---|---|---|
| `scripts/dom-serializer.js` | `packages/capture/upstream/dom-serializer.cjs`（本仓库，已含 SVG 清理加固；上游为 web-to-figma `src/snapshot/dom-serializer.js`） | 只删除 `module.exports` 一行，余下字节不变 |
| `scripts/capture-state.js` | `packages/capture/upstream/capture-state.cjs`；滚动预加载参考 web-to-figma `src/snapshot/screenshotter.js` | 拆分页面时钟与隔离世界脚本；改用 Web Animations API，新增分段截图辅助。CP8 在冻结前恢复 WebKit 未替换的显式 `picture` 占位图。 |
| `../Archive/CaptureBackgroundArchive.swift` | web-to-figma `src/snapshot/background-capture.js` | CP8 移植空元素隔离采样；使用 WKWebView 的截取能力，优先补复杂背景并限制尺寸、次数、像素及时间，不改 `bgSnapshot` 形状。 |
| `figma-importer/` | `apps/renderer/public/figma-importer/`；连接流程参考 web-to-figma `figma-plugin/` | 合并文件导入与本机投递，使用 docs/23 §3.1 协议；与仓库根 `figma-plugin/` 三个文件同步。CP8 同步三处字体家族、宽度样式选择和实际加载日志。 |
