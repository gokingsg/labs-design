# 15 · 纯 Swift 任务卡(X 系列)

> 取代 `13-swiftui-tasks.md` 的 S 系列(混合架构不再执行)。lane 沿用:`S` = SwiftUI/AppKit 应用,`U` = LabsUI,`T` = 测试。
> 依赖 `14-pure-swift-plan.md`;写作用域前缀见每张卡;DoD 与 AGENTS.md 一致。

## A 阶段 · 核心(可先行,不依赖画布)

### X01 工程与外壳
- write: `apps/macos/**`(工程、App、AppModel、MainWindow、菜单、单实例)
- 依赖: 无
- 内容: Xcode 工程;窗口 1120×820(min 900×640);菜单(文件/编辑/窗口/帮助);单实例锁;`Cmd+,` 打开设置;崩溃日志路径。
- 验收: 冷启动 < 2 s;二次启动聚焦;菜单项齐全;无硬编码色值。

### X02 LabsUI 令牌与组件
- write: `packages/ui-macos/**`
- 依赖: X01
- 内容: 令牌(色/圆角/字号/间距/控件高,源自 `theme.css`/`system.css`);`LabsButton/Panel/Badge/Chip/Segmented/Divider/Empty/InlineError/Toast/Sheet`。
- 验收: 与 CSS 令牌逐项对照表;组件快照测试;页面零硬编码。

### X03 PageScaffold 与导航
- write: `apps/macos/Sources/Navigation/**`
- 依赖: X02
- 内容: `Page` 枚举、侧栏分组(工作/设计/资产)、`PageScaffold`(58 工具栏/26 页边距/764 窄内容)、键盘导航、返回栈。
- 验收: 20 页可切换;状态与滚动保持;空态一致。

### X04 ProjectStore(兼容现有数据)
- write: `apps/macos/Sources/Services/Store/**`
- 依赖: X01
- 内容: 读写 `~/Library/Application Support/Labs Design`(与网页版 `Labs Design Browser` 兼容);原子写、版本、锁、备份、结构校验。
- 验收: 现有项目/素材/捕获/风格/日历全部可读;写入后网页版仍可读(双向兼容验证)。

### X05 项目页组
- write: `apps/macos/Sources/Pages/Projects/**`
- 依赖: X03,X04
- 内容: 我的项目、新建(空白/模板 sheet)、项目总览(资料/成员/入口)。
- 验收: 新建/改名/删除;缩略图;错误态。

### X06 文档页
- write: `apps/macos/Sources/Pages/Documents/**`
- 依赖: X03,X04
- 内容: 列表 + 编辑器 + 边编边看;保存与离开确认。
- 验收: 保存后网页版可见;未保存离开确认。

### X07 素材 / 风格 / 灵感
- write: `apps/macos/Sources/Pages/{Assets,Styles,Inspirations}/**`
- 依赖: X03,X04
- 内容: 图库 + 详情 + 来源;风格令牌/规则/预览;灵感远程 feed + 本地模板。
- 验收: 断网降级;收藏/应用风格生效。

### X08 AlphaClient 与账号
- write: `apps/macos/Sources/Services/Alpha/**`
- 依赖: X01
- 内容: `ASWebAuthenticationSession` 登录;会话入 Keychain;`URLSession` SSE(run/input/runlog);错误映射(401/403/无版本);过期重登。
- 验收: 登录/取消/过期三态;SSE 断线按 runlog 恢复;Keychain 无明文。

### X09 工作日历
- write: `apps/macos/Sources/Pages/Calendar/**`
- 依赖: X03,X04
- 内容: 周/月视图、排期编辑、成员多选、拖动改期、周会全屏。
- 验收: 与 T26/T27 行为一致;双窗口同机同步。

### X10 任务与通知
- write: `apps/macos/Sources/Pages/Tasks/**`
- 依赖: X03,X04,X08
- 内容: 筛选、详情、重试、通知已读;任务↔运行记录关联。
- 验收: 状态一致;失败可重试;未读角标同步。

### X11 设置窗口
- write: `apps/macos/Sources/Pages/Settings/**`
- 依赖: X02,X03
- 内容: 6 tab(通用/模型/账号/团队/浏览器/诊断);Keychain;诊断(健康、最近失败)。
- 验收: `Cmd+,`;tab 状态保留;诊断可导出。

## B 阶段 · 重度

> 2026-12-08：X12–X14 已细化为 [docs/19](19-pro-canvas-migration.md) 的 PC00–PC12，领取以 19 为准。

### X12 GraphCanvas 核心
- write: `apps/macos/Sources/Graph/Canvas/**`
- 依赖: X02
- 内容: NSView 自绘;视口(平移/缩放 10–400%);节点/端口/连线绘制;命中测试;框选/多选;拖拽连线;吸附 8px;撤销/重做 100 步。
- 验收: 100 节点画布 60 fps( Instruments 无掉帧);交互无抖动;撤销/重做正确。

### X13 节点库 / 属性 / 辅助
- write: `apps/macos/Sources/Graph/Panels/**`
- 依赖: X12
- 内容: 节点库分组与搜索;属性面板(按能力 schema 动态字段);小地图;适应窗口;网格;空态引导;分组/注释(后置)。
- 验收: 拖入节点、连线、改参、删除全部可用。

### X14 WorkflowRunner
- write: `apps/macos/Sources/Graph/Runner/**`
- 依赖: X08,X12
- 内容: 拓扑排序执行;单节点试跑;跳过(bypass);SSE 进度/日志;失败节点定位;发布编译(应用清单)。
- 验收: 真实 Alpha 工作流跑通 M1→M2 链;失败可重试;发布产物可被应用库读取。

### X15 WebCapture
- write: `apps/macos/Sources/Capture/**`
- 依赖: X01
- 内容: WKWebView 离屏加载;DOM/样式提取;整页截图拼接;资产下载;降级(仅截图+文本);`partial` 标记。
- 验收: 3 个公开站点成功;1 个强反爬站点失败并明确降级;资产 manifest 完整。

### X16 WebsiteCanvas + WebsiteRenderer
- write: `apps/macos/Sources/Website/**`
- 依赖: X02,X04
- 内容: 34 模块库、排序、双宽预览(WKWebView 1440/375)、快照、ZIP 导出(兼容现有包结构)。
- 验收: 新建→编排→双宽快照→导出;导出包离线可打开;与网页版产物结构一致。

## C 阶段 · 收尾

### X17 TeamHub
- write: `apps/macos/Sources/Team/**`
- 依赖: X04
- 内容: `Network.framework` 本地 HTTP;兼容 `/team/health`、`/team/join`、`/team/events`;加入码;成员视图同步。
- 验收: 两台 Mac 同网段加入;事件一致;与旧 Node hub 互通。

### X18 Figma 插件桥
- write: `apps/macos/Sources/Bridge/**`,`figma-plugin/**`
- 依赖: X04
- 内容: 本地端口 9537–9546;投递图层包;插件状态回传;字体缺失报告。
- 验收: 插件导入成功;失败有原因;端口占用顺延。

### X19 3D 画廊
- write: `apps/macos/Sources/Gallery3D/**`
- 依赖: X02
- 内容: SceneKit 重写(或静态封面 + 后置);签名模块展示。
- 验收: 旋转/缩放流畅;或明确标注"未启用"。

### X20 打包 / 签名 / 公证 / 迁移
- write: `apps/macos/scripts/**`
- 依赖: X01,X08,X16,X18
- 内容: `xcodebuild archive`;entitlements;公证;首启数据迁移(从 Labs Design/Labs Design Browser);旧版本检测。
- 验收: 双击启动;首次授权;旧数据可见;`codesign --verify --deep --strict`;`spctl` 通过。

### X21 测试与视觉回归
- write: `apps/macos/Tests/**`
- 依赖: X05–X19
- 内容: 单测(Store/Alpha 解码/Runner 拓扑)、UI 快照(关键页 3 尺寸)、画布交互测试(虚拟事件)、端到端(新建→画布→运行→导出)。
- 验收: 连续 3 次稳定;快照阈值记录;`xcodebuild test` 通过。

## 领取顺序

```
X01 → X02 → X03 → (X05,X06,X07,X09,X11) 并行
X01 → X04 → X05/X06/X07/X09
X01 → X08 → X10
X02 → X12 → X13 → X14
X01 → X15 ; X02/X04 → X16
X04 → X17,X18 ; X02 → X19
X01/X08/X16/X18 → X20 ; 全部 → X21
```

## 与旧任务的关系

- T01–T03、T04/T05(本地服务与 API,若纯 Swift 则由 X04/X08/X14/X16 取代)、S01–S14 全部作废,仅作为历史参考。
- 现有 Web 应用冻结为**回归基准**:任何页面行为争议,以它为准核对,不再开发新功能。
