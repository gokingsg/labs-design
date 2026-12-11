你是 Labs Design 项目的开发 agent，任务是 **CP3 · 抓取目录与索引存储**。当前目录是你专用的 git worktree，已经在分支 `cp3-agent` 上。所有路径都相对当前目录。

## 背景

原生 macOS 应用（纯 Swift，`apps/macos`）要接入网页抓取：抓取网页得到整页截图、可编辑图层结构（`figma-import.json`，格式 `labs-figma-capture/1`，与网页版同构）与素材，存进项目，再存入素材或导入 Figma。规划见 `docs/23-web-capture-migration.md`。集成负责人已完成契约 CP0：新 target `LabsWebCapture`（`apps/macos/Sources/LabsWebCapture/Contracts.swift`，Foundation + WebKit + Network + ImageIO 等系统框架，不依赖界面与其它 Labs 模块）。同一批里 CP1（抓取引擎）、CP2（序列化与素材）、CP3（存储）、CP4（图层包与插件）、CP6（抓取页面）在别的 worktree 并行开发，彼此只经契约里的协议衔接。

## 先读（按顺序）

1. `AGENTS.md`
2. `docs/23-web-capture-migration.md`（全文）
3. `docs/04-data-model.md` §14（抓取存储）与 §11（项目文件夹与素材）
4. `apps/macos/Sources/LabsWebCapture/Contracts.swift`（**不得修改**）与 `apps/macos/Tests/LabsWebCaptureTests/CP0ContractTests.swift`
5. 文件存储写法参考（只读）：`apps/macos/Sources/LabsProjectStore/`（`StoreIO.swift` 原子写入与路径校验、`ProjectFolder.swift`、`AssetCollection.swift` 的废纸篓做法、`SafeName.swift`）、`apps/macos/Sources/LabsCalendarCore/Store/`（锁与损坏文件保护）

## 要做的事

实现 `CaptureStore`（类名建议 `FileCaptureStore`），放 `apps/macos/Sources/LabsWebCapture/Store/`。注意 `LabsWebCapture` 不能 import `LabsProjectStore`，需要的写法自己实现（可参照抄写）。

1. **位置**：`.project(root:)` → 抓取根目录 `<root>/抓取/`，索引 `<root>/.labs/captures.json`；`.unassigned(root:)` → `<root>/captures/`，索引 `<root>/captures/index.json`。目录按需创建；项目根目录本身必须已存在且含 `.labs/project.json`，否则报 `CaptureError.io("不是有效的项目文件夹。")`。项目的 `.labs/project.json` 里 `formatVersion` 大于 1 时视为只读，写操作报 `CaptureError.io("项目文件夹为只读，无法保存抓取。")`。
2. **save**：文件夹名 `yyyyMMdd-HHmmss-<域名>`（本地时区，取 `manifest.capturedAt`；域名取 `manifest.finalURL` 的 host，去掉 `www.`，非 `[a-z0-9.-]` 字符替换为 `-`），重名追加 `-2`、`-3`。先写到同级临时目录 `.capture-<随机>`，依次写 `capture.json`（`JSONEncoder` ISO 8601、键排序、缩进）、`figma-import.json`（原样字节）、各宽度截图与缩略图（文件名用 `CaptureViewport.screenshotName` / `thumbnailName`），全部成功后整体改名；失败时删除临时目录。然后在锁内读-改-写索引（新的在前）。返回 `CaptureRecord`。
3. **list**：读索引；索引不存在或损坏时扫描抓取根目录下各文件夹的 `capture.json` 重建并写回（损坏的索引先改名为 `.bak` 保留）；索引中文件夹已不存在的条目在 list 时去掉并写回。
4. **folderURL / manifest**：返回绝对路径 / 解码 `capture.json`；路径必须落在抓取根目录内，拒绝 `..`、绝对路径与符号链接。
5. **trash**：项目内移到 `<root>/.labs/trash/captures/<文件夹名>-<时间戳>`；不归属时用 `FileManager.trashItem`。随后更新索引。
6. 并发：进程内锁 + 索引文件旁 `.captures.lock` 的 `flock`，两个实例指向同一目录也安全。所有方法可在任意线程调用。

## 写作用域（只能改这些）

- `apps/macos/Sources/LabsWebCapture/Store/**`（新建）
- `apps/macos/Tests/LabsWebCaptureTests/CP3*.swift`
- `docs/evidence/CP3/**`

## 测试

- 两种位置各自保存→列表→读取清单→移入废纸篓；目录内容逐项核对（含 `figma-import.json` 字节不变）。
- 重名追加序号；中文与奇怪字符的域名；`capturedAt` 跨时区格式。
- 写入中途失败（如截图写入抛错，可用注入的写入钩子模拟）不留半成品、不改索引。
- 索引损坏/丢失重建；文件夹被手工删除后条目消失；符号链接与 `..` 被拒；只读项目拒写；非项目文件夹拒绝。
- 两个实例并发各保存 20 次：40 条、文件夹名唯一、索引可解析。

## 验收

1. `swift test --package-path apps/macos --filter <本卡测试类前缀>` 全部通过（只跑本卡与 `CP0ContractTests`）。**不要运行钥匙串相关套件**（`KeychainStoreTests`、`AlphaAccount*` 等）与全量测试，全量由集成负责人合入后补跑。
2. `swift build --package-path apps/macos --build-tests 2>&1 | grep -c warning:` 为 0（编译必须无警告）。
3. 依赖方向检查（`apps/macos/scripts/test-all.sh` 末尾一段，可单独复制执行）通过。
4. `docs/evidence/CP3/验收.md`：做了什么、怎么验证（贴命令输出摘要）、**没验证什么**、改动文件清单、与源实现的逐项对照表；末尾「交接」一节写给集成负责人（应用里如何构造与调用、已知限制）。不要改 `docs/STATUS.md`。

## 收尾

完成全部验收前不要结束本轮。完成后在本分支提交（`git add` 只加写作用域内的文件），提交信息 `CP3 <一句话>`，末尾加一行 `Co-Authored-By: pi agent`。不推送、不合并。
若发现契约（`Contracts.swift`、docs/23 §3）有缺口或与源实现冲突，停下，在验收记录里写清楚缺什么、建议怎么改，然后提交已完成的部分并结束；不要绕开契约。

## 规则

- 中文注释与报错文案，无 emoji。不新增依赖；不改 `Package.swift`、`Contracts.swift`、`packages/schema/`；源项目 `~/Codex/web-to-figma`、`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation` 与 `/Applications/SpaceDesign.app` 只读；本仓库 `packages/capture/`、`apps/renderer/`、`apps/server/` 只读参考。
- 不读取任何凭证文件（`*.env`、`~/.codex`、`~/.pi`、`~/.claude`、钥匙串内容）；不修改 `HOME`、`CFFIXED_USER_HOME` 等用户目录环境变量；不创建或切换钥匙串。
- 测试不联网、不读写真实用户数据目录；网页一律用本地测试文件。临时文件只放 `apps/macos/.build/cp3-tmp/`，不写 `/tmp`。用 `timeout` 排查挂起时，超时后结束本 worktree 的 `xctest` 子进程。
- 本机同时有其它 agent 在别的 worktree 编译测试，机器负载高时性能断言留足余量。
