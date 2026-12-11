你是 Labs Design 项目的开发 agent，任务是 **CP4 · Figma 图层包与 Labs 插件**。当前目录是你专用的 git worktree，已经在分支 `cp4-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）要接入网页抓取：抓取网页得到整页截图、可编辑图层结构（`figma-import.json`，格式 `labs-figma-capture/1`，与网页版同构）与素材，存进项目，再存入素材或导入 Figma。规划见 `docs/23-web-capture-migration.md`。集成负责人已完成契约 CP0：新 target `LabsWebCapture`（`apps/macos/Sources/LabsWebCapture/Contracts.swift`，Foundation + WebKit + Network + ImageIO 等系统框架，不依赖界面与其它 Labs 模块）。同一批里 CP1（抓取引擎）、CP2（序列化与素材）、CP3（存储）、CP4（图层包与插件）、CP6（抓取页面）在别的 worktree 并行开发，彼此只经契约里的协议衔接。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）
3. `docs/04-data-model.md` §14（抓取存储）与 §11（项目文件夹与素材）
4. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）与 `apps/macos/Tests/LabsWebCaptureTests/CP0ContractTests.swift`
5. `docs/23` §3.1 插件与桥接协议 `labs-figma-bridge/1`（**以它为准**；桥接服务端由第 2 批的 CP5 实现）
6. 源实现（只读）：`packages/capture/figma-bundle.mjs`（图层包条目与导入说明原文）；`apps/renderer/public/figma-importer/`（Labs 离线导入插件：`manifest.json`、`code.js`、`ui.html`）；`~/Codex/web-to-figma/figma-plugin/`（实时投递插件：UI 轮询本机端口、`networkAccess.devAllowedDomains` 写法）与 `~/Codex/web-to-figma/src/web-import/public/index.html`（连接引导文案）

## 要做的事

### 1. ZIP 写入器（`apps/macos/Sources/LabsWebCapture/Figma/ZipWriter.swift`）

不新增依赖：自写 ZIP（本地文件头、中央目录、结尾记录），压缩用系统 Compression 框架的 raw deflate（`COMPRESSION_ZLIB` 产出即 raw deflate），CRC32 自己实现或用 zlib 系统库（`import zlib` 若可用且不算新增依赖，否则自写表驱动）。支持目录条目、UTF-8 文件名（设通用标志位 bit 11）、固定修改时间（保证同输入同输出字节）。不需要 ZIP64（单包超过 4 GB 时报错）。这个写入器以后网站导出也会复用，接口保持通用：`append(path:data:)`、`finish() -> Data` 或写文件。

### 2. 图层包（`FigmaBundleWriting` 实现，`Figma/FigmaBundleWriter.swift`）

条目与网页版 `writeFigmaBundle` 一致：`figma-import.json`（抓取目录里的原样字节）、`figma-importer/manifest.json`、`figma-importer/code.js`、`figma-importer/ui.html`、`导入说明.txt`（文本照网页版，插件名一致）、抓取目录里存在的 `pc.png` / `mobile.png`。插件文件从本 target 资源 `Resources/figma-importer/` 读取（读取顺序：`Bundle.main.resourceURL` 下的资源包优先，找不到再 `Bundle.module`，参考 `apps/macos/Sources/LabsGraphRunner` 中资源查找写法）。先写同级临时文件再改名。`figma-import.json` 缺失或 `format` 不是 `labs-figma-capture/1` 时报 `CaptureError.io("抓取记录缺少可导入的图层文件，请重新抓取。")`。

### 3. 合并后的 Labs 插件（源码放仓库根 `figma-plugin/`，同步一份到 `Resources/figma-importer/`）

以 `apps/renderer/public/figma-importer/` 为基础（重建代码 `code.js` 不改算法），加入「连接 Labs Design」：
- `manifest.json`：名称「Labs Design · 网页图层导入」、id `labs-design-web-layer-importer` 不变；`networkAccess.allowedDomains: ["none"]`，`devAllowedDomains` 列出 `http://localhost:9537`…`9546` 与对应 `http://127.0.0.1:` 地址，`reasoning` 写明只连接本机 Labs Design。
- `ui.html`：两个页签「从文件导入」（原功能）与「连接 Labs Design」。连接页：依次探测 9537–9546 的 `/api/server-info`，只认 `appId == "labs-design"`；连上后每约 1.5 秒轮询 `/api/pending`；有任务时 `GET /api/captures/<id>?requestId=`、`POST /api/sync-start`，把 JSON 交给与文件导入**同一条**重建路径，完成后 `POST /api/sync-done`（带每个宽度的 `frameId` 与 `nodeCount`，失败带 `error`）。状态文案：未找到 Labs Design / 已连接，等待发送 / 正在导入 / 已导入 / 失败原因；断开后自动重连。网络请求只在 UI iframe 里发（Figma 插件主线程没有网络）。
- 不得引入外部脚本、CDN、字体；文案中文、无 emoji。
- 在 `figma-plugin/README.md` 写安装方法（「插件 → 开发 → 从 manifest 导入插件」）与两种用法。
- 加一个 Node 内置 `node:test` 的离线测试 `figma-plugin/tests/*.test.mjs`（不新增 npm 依赖），用假的 `fetch` 验证 UI 端的端口探测、appId 过滤与协议调用顺序（把 UI 逻辑拆到可测试的纯函数或单独脚本里，由 `ui.html` 内联引用的方式自定）。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebCapture/Figma/**`（新建）
- `apps/macos/Sources/LabsWebCapture/Resources/figma-importer/**`，以及 `Resources/SOURCE.md` 中 `figma-importer/` 那一行
- `figma-plugin/**`（仓库根，新建）
- `apps/macos/Tests/LabsWebCaptureTests/CP4*.swift`
- `docs/evidence/CP4/**`

## 测试

- ZIP：多文件含中文名、空目录条目、0 字节文件、1 MB 随机数据；用 `/usr/bin/unzip -t` 与 `/usr/bin/ditto -x -k` 校验能解开且内容一致（测试里用 `Process` 调这两个系统工具只作校验）；同输入两次输出字节相同。
- 图层包：用一个假的抓取目录（自建 `figma-import.json` 与 PNG）生成，条目清单与网页版一致；缺文件与格式错误报错文案。
- 插件：`node --test figma-plugin/tests/` 通过；`Resources/figma-importer/` 与 `figma-plugin/` 中三份插件文件内容一致（Swift 测试里比对）。
- 证据：图层包条目清单、插件两种页签的界面说明（无法在 Figma 内实测的部分如实写「未在 Figma 中验证」）。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP4/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP4 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp4-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
