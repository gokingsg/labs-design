# 13 · SwiftUI 改写任务卡

> 依赖 `docs/12-swiftui-rewrite.md`。lane 新增:

> **2026-12-02 修订:本 S 系列任务卡已被 [15-pure-swift-tasks.md](15-pure-swift-tasks.md) 的 X 系列取代,不再执行;保留作为历史参考。**
> `S` = SwiftUI 外壳/页面(`apps/macos/`),`U` = 组件库(`packages/ui-macos/`),`T` = 测试。
> 现有 Node 服务与 Web 页面保持不动,仅新增承载入口;任何对 `apps/server` 的改动需按 lane B 规则。

## S01 SwiftUI 工程骨架
- write: `apps/macos/**`(工程、App、AppModel、MainWindow)
- 依赖: 无
- 内容: Xcode 工程(`LabsDesign.app`);单窗口(1120×820,min 900×640);标题栏;`AppModel` 持有 API 客户端与服务状态;菜单(文件/编辑/窗口)。
- 验收: 冷启动出现窗口;菜单可用;窗口尺寸与现有 Electron 一致;无硬编码色值(用 S03 令牌)。

## S02 侧车进程管理
- write: `apps/macos/Sources/Services/ServiceProcess.swift`
- 依赖: S01
- 内容: `Process` 启动 `apps/server/src/main.mjs`;解析 ready(端口);`/api/health` 轮询;退出清理;崩溃重启 ≤3;数据目录 `~/Library/Application Support/Labs Design`。
- 验收: 端口顺延正确;杀侧车自动重启一次;退出无残留进程(`ps` 核对)。

## S03 LabsUI 令牌与基础组件
- write: `packages/ui-macos/**`
- 依赖: S01
- 内容: `LabsTokens`(色/半径/字号/间距/控件高);`LabsButton`(primary/secondary/quiet/icon,36 高)、`LabsPanel`、`LabsBadge`(24)、`LabsChip`(28)、`LabsSegmented`(32)、`LabsDivider`、`LabsEmpty`、`LabsInlineError`、`LabsToast`。
- 验收: 与 `theme.css` / `system.css` 令牌逐项一致(附对照表);单测快照 3 个状态;页面零硬编码。

## S04 PageScaffold 与导航
- write: `apps/macos/Sources/Navigation/**`
- 依赖: S03
- 内容: `Page` 枚举(projects/new-project/project/documents/assets/styles/inspiration/calendar/tasks/account/service/settings/export/canvas/apps/website);`PageScaffold`(título 17/副标题 12/动作/窄内容 764);侧栏分组(工作/设计/资产)与选中态;键盘导航。
- 验收: 12 个页面可切换;返回保持滚动与选中;窄内容页居中。

## S05 项目页组
- write: `apps/macos/Sources/Pages/Projects/**`
- 依赖: S04
- 内容: 我的项目(列表/搜索/排序/缩略图)、新建项目(空白/模板,sheet 764×640)、项目总览(资料、成员、入口)。
- 验收: 读 `/api/state` 与 `/api/projects`;新建后出现在列表并打开;错误态一致。

## S06 文档页
- write: `apps/macos/Sources/Pages/Documents/**`
- 依赖: S04
- 内容: 文档列表 + 编辑器(边编边看项目设计);保存/离开提示;与现有 `/api` 契约一致。
- 验收: 保存后重开内容一致;未保存离开有确认。

## S07 素材 / 风格 / 灵感
- write: `apps/macos/Sources/Pages/{Assets,Styles,Inspirations}/**`
- 依赖: S04
- 内容: 素材图库 + 详情(来源、被引用);风格库(令牌、规则、预览);灵感流(远程 feed + 本地模板)。
- 验收: 断网时灵感页展示本地数据;收藏/应用风格生效。

## S08 画布承载(WKWebView)
- write: `apps/macos/Sources/Surfaces/**`,`apps/renderer/src/bridge.ts`
- 依赖: S04,S02
- 内容: `WebSurfaceView` 加载 `#canvas`/`#apps`/`#website`;上下文(项目 ID)通过 URL 参数 + `WKScriptMessageHandler` 传递;原生返回/工具栏与 Web 状态同步;拦截非本机 origin。
- 验收: 三个画布可打开指定项目;编辑保存后原生页数据刷新;外部链接被拦截。

## S09 账号与服务窗口
- write: `apps/macos/Sources/Pages/Account/**`
- 依赖: S04,S02
- 内容: 账号卡(本人/团队/权限)、Alpha 登录(系统浏览器 + 回调)、会话入 Keychain、过期重登、退出;服务连接诊断。
- 验收: 登录/取消/过期三态;重启后会话恢复;Keychain 无明文。

## S10 工作日历
- write: `apps/macos/Sources/Pages/Calendar/**`
- 依赖: S04
- 内容: 周/月视图、新建/编辑排期、成员多选、拖动改期、周会全屏。
- 验收: 与现有网页版行为一致(对照 T26/T27 验收);周月切换保持视图。

## S11 任务与通知
- write: `apps/macos/Sources/Pages/Tasks/**`
- 依赖: S04
- 内容: 任务筛选(进行中/待选择/完成/失败)、详情、重试、通知已读。
- 验收: 状态与 `/api` 一致;失败可重试;未读角标同步。

## S12 设置窗口
- write: `apps/macos/Sources/Pages/Settings/**`
- 依赖: S03,S04
- 内容: 6 tab(通用/模型/账号/团队/浏览器/诊断);独立 `Settings` 窗口(`Cmd+,`);密钥入 Keychain。
- 验收: `Cmd+,` 打开;tab 状态保留;诊断显示端口/健康/最近失败。

## S13 打包、签名、公证、迁移
- write: `apps/macos/scripts/**`,`scripts/migrate-macos.sh`
- 依赖: S02,S08,S09
- 内容: `xcodebuild archive`;把 Node 侧车与 Playwright 资源拷入 `.app/Contents/Resources`;嵌套签名(侧车→app);公证;首次启动迁移数据目录与账号会话。
- 验收: 双击启动;首次授权引导;旧数据可见;`codesign --verify --deep --strict` 通过。

## S14 测试与视觉回归
- write: `apps/macos/Tests/**`,`tests/macos/**`
- 依赖: S05–S12
- 内容: XCTest(模型/API 解码/进程管理);UI 快照(关键页面 3 尺寸);桥接测试(原生↔Web);端到端(新建→画布→保存→导出)。
- 验收: 连续 3 次稳定;快照差异阈值记录;CI 可跑(本机 `xcodebuild test`)。

## 领取顺序

```
S01 → S03 → S04 → (S05, S06, S07, S10, S11, S12) 并行
S01 → S02 → S08, S09
S13 在 S02/S08/S09 后;S14 在页面稳定后
```

## 与现有任务卡的关系

- T01–T03(Electron 壳/进程/打包)不再执行,由 S01/S02/S13 取代;其余任务卡(T04–T18)继续有效,但"前端"部分由 S05–S12 承接。
- 现有 Web 前端继续存在,作为画布承载页与回归基准,不删除。
