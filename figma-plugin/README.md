# Labs Design · 网页图层导入

## 安装

1. 打开 Figma 桌面端，新建或打开要接收图层的设计文件。
2. 在「插件 → 开发 → 从 manifest 导入插件」中，选择本目录的 `manifest.json`。也可以选择解压图层包后的 `figma-importer/manifest.json`。
3. 从开发插件列表运行「Labs Design · 网页图层导入」。保留 `manifest.json`、`code.js` 和 `ui.html` 在同一目录。

## 从文件导入

解压 Labs Design 导出的图层包。在默认页签「从文件导入」选择 `figma-import.json`，按需切换布局，再点「导入当前文件」。图像素材内嵌在 JSON 中；本方式不连接 Labs Design 或互联网。导入后检查报告中的字体替换和布局差异。

## 连接 Labs Design

保持目标 Figma 文件打开并切换到「连接 Labs Design」。在本机 Labs Design 的抓取详情点「发送到 Figma」。保持插件和此页签打开：显示「已连接，等待发送」后，插件会自动接收任务并把图层写到当前文件。独立版「网页转 Figma」不会被识别为 Labs Design；若连接中断，插件会自动重连。

实时投递只在本机连接原生 Labs Design 的桥接服务（需 CP5 接入，协议见 `docs/23-web-capture-migration.md` §3.1）。开发版插件仅开放本机回环端口 9537–9546，不访问公网。

## 维护

`code.js` 沿用网页版插件的重建逻辑。`ui.html` 内联协议逻辑，不加载外部脚本。更新三个插件文件后，将它们同步到 `apps/macos/Sources/LabsWebCapture/Resources/figma-importer/`，并运行 `node --test figma-plugin/tests/` 与 CP4 Swift 测试。
