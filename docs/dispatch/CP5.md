你是 Labs Design 项目的开发 agent，任务是 **CP5 · Figma 实时投递桥接**。当前目录是你专用的 git worktree，已经在分支 `cp5-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）接入网页抓取，规划见 `docs/23-web-capture-migration.md`。第 1 批已合入 main：CP0 契约、CP3 抓取存储（`FileCaptureStore`）、CP4 图层包与合并后的 Labs Figma 插件（`figma-plugin/`，含「连接 Labs Design」页签，协议逻辑在 `figma-plugin/ui.html` 的 `createLabsBridge`，离线测试在 `figma-plugin/tests/`）。CP1、CP2、CP6 仍在别的 worktree 并行开发。你的任务是在应用里实现插件要连的本机桥接服务。

## 先读（按顺序）

1. `AGENTS.md`（尤其 §1 规则 8：端口只从 docs/03 §3 取）
2. `docs/23-web-capture-migration.md`，**§3.1 协议 `labs-figma-bridge/1` 是唯一标准**
3. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（`FigmaBridge`、`FigmaBridgeState`、`CaptureLayout`；**不得修改**）
4. `figma-plugin/ui.html`（插件端如何探测、轮询、取数、回报；你的服务必须让它原样工作）与 `figma-plugin/tests/bridge.test.mjs`
5. `docs/evidence/CP4/验收.md`（CP4 交接说明）
6. 参考（只读）：`~/Codex/web-to-figma/src/web-import/server.js`（同类服务的 Node 实现：CORS 头、端口顺延、任务状态）

## 要做的事

实现 `FigmaBridge`（类名建议 `LocalFigmaBridge`），放 `apps/macos/Sources/LabsWebCapture/Bridge/`。

1. **监听**：Network.framework（`NWListener`，TCP），只绑定 `127.0.0.1`（`requiredLocalEndpoint` 或 `NWParameters.requiredInterfaceType = .loopback` + 本机地址，自行验证不监听其它网卡），端口从 9537 起顺延到 9546，被占用就试下一个，全部失败 `state = .failed("本机端口 9537–9546 均被占用，无法连接 Figma 插件。")`。不新增依赖。`start()` 幂等；`stop()` 关闭监听与所有连接。
2. **HTTP**：自写最小 HTTP/1.1 解析（请求行、头、`Content-Length` 体；不支持分块，遇到回 411/400）；请求头总长 ≤ 16 KB、体 ≤ 1 MB，超出回 413；单连接空闲 10 秒断开；每个响应带 `Connection: close` 即可。所有响应带 §3.1 规定的头（`Access-Control-Allow-Origin: *`、`Access-Control-Allow-Methods: GET, POST, OPTIONS`、`Access-Control-Allow-Headers: Content-Type`、`Cache-Control: no-store`），`OPTIONS` 回 204，并在预检时加 `Access-Control-Allow-Private-Network: true`（Figma 桌面端基于 Chromium，本地网络预检需要）。只接受 `Host` 为 `127.0.0.1:<端口>` 或 `localhost:<端口>` 的请求（防 DNS 重绑定），否则 403。
3. **路由**：完全按 §3.1：`server-info`、`pending`、`captures/<id>`、`sync-start`、`sync-done`，其它 404 `{"error":"没有此功能"}`。`serverId` 每次 `start()` 随机生成。`captures/<id>` 读排队时记下的抓取目录里的 `figma-import.json` 原样字节（读时才读盘，文件不存在回 410 `{"error":"抓取记录已被删除"}`）。
4. **队列与状态**：`enqueue(captureFolder:title:)` 校验目录内 `figma-import.json` 存在且 `format == "labs-figma-capture/1"`（否则抛 `CaptureError.io("抓取记录缺少可导入的图层文件，请重新抓取。")`），生成 id 与 requestId，覆盖尚未开始的旧任务（已 sync-start 的任务未完成前新排队仍然覆盖，但旧任务的 sync-done 回 `{"ok":false}`）。`state`：未启动 `.stopped`；监听中且 8 秒内无轮询 `.listening(port:)`；有轮询 `.connected(port:pluginVersion:)`（版本取 `pending?plugin=`）。
5. **给界面的事件**：在实现类上加可观察的结果（例如 `@Published` 或回调 `onEvent`）：任务已被插件取走、导入成功（各宽度节点数）、导入失败（原因）。这是实现类的公开 API，不改契约；在验收记录写清楚 CP6/CP7 如何接。`FigmaBridge` 是 `@MainActor`，网络回调切回主线程再改状态。
6. **docs/03 §3**：把端口表「捕获桥接(预留)」一行改为已启用：`捕获桥接 | 9537–9546 | 原生 app「发送到 Figma」时启用，只监听 127.0.0.1，顺延取第一个空闲端口 | 与 web-to-figma 同段；插件按 appId 区分`（只改这一行）。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebCapture/Bridge/**`（新建）
- `apps/macos/Tests/LabsWebCaptureTests/CP5*.swift`
- `figma-plugin/tests/cp5-*.mjs`（端到端脚本，只新增，不改插件本身）
- `docs/03-architecture.md` 端口表那一行
- `docs/evidence/CP5/**`

## 测试

- Swift 单测用 `URLSession` 打本机端口（只连 127.0.0.1，不连外网）：五个路由的正常与异常；CORS 与预检头；Host 校验；超大请求体 413；端口被占用时顺延（测试里先自己占 9537）；全部占用的失败文案（可用注入的端口范围测）；enqueue 校验；覆盖旧任务；`sync-done` 成功判定；`state` 随轮询与超时变化（超时时长可注入缩短）；`stop()` 后端口释放。
- **端到端**：写 `figma-plugin/tests/cp5-e2e.mjs`，用 Node 内置能力从 `figma-plugin/ui.html` 取出 `createLabsBridge` 那段脚本（照 `bridge.test.mjs` 的加载方式），用真实 `fetch` 连你的桥接，`importLayers` 用假实现返回节点数；Swift 测试里起桥接、排一个假抓取目录、用 `Process` 运行 `node figma-plugin/tests/cp5-e2e.mjs <端口>`，断言插件走完 探测→轮询→取数→sync-start→sync-done 且桥接收到成功事件。找不到 `node` 时该用例 `XCTSkip` 并在验收里写明。
- 证据：端到端日志摘要写进验收记录。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP5/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP5 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp5-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
