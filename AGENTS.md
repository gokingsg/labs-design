# AGENTS.md — Labs Design 作业手册

本文件对**所有参与 Labs Design 的 agent** 生效。开工前必须按顺序读完:

1. 本文件
2. `docs/02-product-and-scope.md`(范围,防止越界)
3. `docs/03-architecture.md`(进程/端口/迁移映射)
4. `docs/04-data-model.md`(数据契约,改数据模型必须走审批)
5. 与你任务相关的那一篇(`05` 前端 / `06` 能力网关 / `07` 导出 / `09` 任务卡)
6. `docs/STATUS.md`(当前进度与占用中的写作用域)

## 1. 硬规则(违反即返工)

1. **不修改源项目**:`~/Codex/Sea Cloud/design-canvas`、`~/Codex/sea-ai-design-transformation`、`~/Codex/web-to-figma` 只读;迁入代码请拷贝到本仓库对应目录并记录来源。
2. **不改逆向目标**:`/Applications/SpaceDesign.app` 只读。
3. **UI 文案中文,禁止 emoji**(用户可见文本、文档、提交信息)。装饰用 SVG / typographic symbols(`→ · ✓ ｜/`),不用彩色表情。
4. **mock 必须标注**:任何演示数据、假模型输出、占位实现,必须在 UI 和返回值里显式标注(`mock: true` 或 `notes`),不得冒充真实模型结果。这是三个源项目共同的既有原则,继续执行。**原生 app 补充(2026-12-09,负责人决定)**:原生 app 不再提供模拟试跑(工具栏改为真实「运行整图」),执行结果不再区分「模拟 / 真实结果 / 待复核」,界面不显示这类徽标;因此正式环境不得再产生 `mock: true` 的结果。测试用回放传输层(MockAlphaTransport)产生的数据仍在数据层标 `mock: true`,只用于测试。
5. **写作用域**:一个任务只改自己声明的目录;跨域改动必须先改任务卡(在 `docs/09` 里更新 scope)并通知负责人。
6. **不新增依赖**未经负责人批准;确需新增,在任务卡里写明包名、版本、用途、体积影响。
7. **安全红线**:渲染进程 `contextIsolation: true` / `nodeIntegration: false`;预览页必须走 CSP sandbox;不得在 Node 侧执行 agent 生成的代码;不得做"剥离 quarantine + 静默替换 app"的自动更新。
8. **端口只从 03 §3 的分配表取**,禁止临时占用未登记端口。

## 2. 目录与写作用域约定

```
apps/macos/        SwiftUI 原生外壳与页面(Xcode 工程)                 [lane S]
packages/ui-macos/ LabsUI 令牌与组件(与 theme.css 一一对应)          [lane U]
apps/desktop/      Electron 主进程(过渡期保留;随 SwiftUI 迁出退役)   [lane A]
apps/server/       本地 Node 服务(API、项目存储、能力网关、导出)      [lane B]
apps/renderer/     React 前端(画布承载页与回归基准)                   [lane C]
apps/node-canvas/   原 node-canvas 画板(拷自 sea-ai,见 SOURCE.md)      [lane C/B]
packages/schema/   数据契约(zod/Swift Codable 同源)                    [lane D,需审批]
packages/render/   编译/渲染/检查/导出引擎                             [lane E]
packages/modules/  白模模块库与示意图                                  [lane E]
packages/capture/  capture 引擎(继承 web-to-figma snapshot)          [lane F]
packages/graph/    P2 节点引擎(仅允许放空接口与类型,P0 不实现)        [lane G]
docs/              文档(所有人只追加自己任务相关章节)
tests/             单元/浏览器/管线测试(Swift 侧放 apps/macos/Tests)
```

### SwiftUI 改写附加规则(2026-12-02 起)

1. 页面只能使用 `LabsTokens` 与 `LabsUI` 组件,**禁止硬编码颜色/字号/圆角**(评审项)。
2. 二级页面必须走 `PageScaffold`(见 docs/12 §5),不允许自定义页头样式。
3. **纯 Swift 边界**:不引入 Node/Electron 侧车;应用界面不得用 WKWebView 承载。WKWebView 只作 HTML 渲染器(预览生成的设计、抓取网页、双宽预览),且只加载本地文件或受控 URL,拦截其它导航。
4. 账号会话只进 Keychain;不得写入明文配置文件。
5. 打包:单一二进制 + 嵌套资源;公证;不做自动更新、不剥离 quarantine。
6. 画布(GraphCanvas)为 AppKit 自绘子系统,UI 线程不得做重计算;节点执行走 `WorkflowRunner`,禁止在 UI 层直接调网络。

- 每个任务卡在 `docs/09-agent-tasks.md` 里声明 `write:` 前缀;只改这些前缀下的文件。
- `packages/schema/` 的改动必须单独一个 PR/提交,并由负责人 review(它是所有 agent 的公共契约)。

## 3. 完成定义(Definition of Done)

一个任务算完成,必须同时满足:

1. 代码可运行:`pnpm typecheck` 与相关测试通过(前端改动附 Playwright 断言或截图证据;后端附单测)。
2. 行为可复现:在任务卡"验收"一节列出的命令/操作下,结果与预期一致;截图或日志写入 `docs/evidence/<task-id>/`。
3. 契约未破坏:`docs/04`、`docs/06` 的接口若有变更,已同步更新文档并在任务卡注明。
4. `docs/STATUS.md` 已更新:任务状态、写作用域释放、遗留问题。
5. 没有引入未标注的 mock;没有未登记端口;没有触碰源项目与逆向目标。

## 4. 提交与交接

- 提交信息:`<task-id> <一句话>`,例如 `T07 capture: 接入 URL 抓取与素材落盘`。
- 交接时在 `docs/STATUS.md` 写:完成了什么、没完成什么(为什么)、下一步依赖谁、风险点。
- 发现与本仓库规格冲突的事实(源项目行为与文档不符),**以事实为准并立即更新文档**,在 STATUS 里记录"规格修正"。

## 5. 常见坑(来自源项目实战)

- `page.evaluate` 不要传带具名函数/const 箭头函数的函数体(tsx/esbuild 注入 `__name`,浏览器没有)。
- esbuild 插件 filter 不支持 `/u` 标志。
- sandbox 预览页不要写 meta CSP(`'self'` 不匹配不透明源),用响应头。
- models.json 里模型未声明 `"input": ["text","image"]` 会被判定不能看图,Design 阶段选不到。
- 端口占用会静默失败:所有服务启动都要"绑定失败→报错→换端口"的显式处理。
- 设计代码导出前的 1440/375 双宽渲染是硬门禁,不允许"没渲染就导出"。

## 6. 升级与询问

遇到以下情况**停下来问**,不要自行决定:

- 需要改数据模型(`packages/schema/`)
- 需要新增依赖或新端口
- 需要动 Electron 安全配置
- 需要决定"是否把某能力标为 mock"
- 任务卡与实现冲突,或与源项目事实冲突且无法两全
