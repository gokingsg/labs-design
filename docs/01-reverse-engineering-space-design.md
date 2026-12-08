# 01 · SpaceDesign 逆向成果

> 对象:`/Applications/SpaceDesign.app`(v1.2.5 / build 46,bundle `dev.space.SpaceDesign`)
> 方法:REA 静态分析(Mach-O 元数据、Swift 符号 demangle、字符串/内嵌脚本提取、关键函数定向反汇编)+ 本机运行痕迹。
> 未启动应用、未联网、未修改目标。
> 完整证据链见 `../SpaceDesign-逆向分析报告.md`;本篇是**给 Labs Design 用的结论版**。
> 证据等级标注:`[观察]` 直接读到;`[推导]` 由多项观察合并;`[未决]` 无法闭环。

## 1. 目标身份 `[观察]`

| 项 | 值 |
|---|---|
| 版本 | 1.2.5(CFBundleVersion 46) |
| Bundle ID | `dev.space.SpaceDesign` |
| 二进制 | Mach-O universal(x86_64 + arm64),总 35,471,328 B;arm64 切片 17,547,232 B |
| SHA-256 | `b84104d94dc900a104ff4660298ef5b1dacba5006ff0d44b56d191d83663e710` |
| UUID | `3C273F66-6F77-3C9D-8B78-59A4FF023EA9` |
| 构建 | `platform=MACOS, minos=14.0, sdk=26.1, LD=1230.1` |
| 依赖 | Foundation / AppKit / SwiftUI / WebKit / AVFoundation / CryptoKit / Security / IOKit / Combine / CoreTransferable |
| 资源 | 仅 `AppIcon.icns`;其余全部编译进可执行文件(无 .lproj、无外部脚本包) |

## 2. 分发与信任 `[观察]`

- ad-hoc 签名:identifier `dev.space.SpaceDesign`,**无 Team ID、无时间戳、无 Hardened Runtime、无 entitlements**。
- `NSAppTransportSecurity.NSAllowsArbitraryLoads = true`(ATS 全局放开)。
- 内嵌 `/bin/bash` 更新器(字符串偏移约 `0x45d9a0`):等待旧进程退出 → 备份 `*.updating-old.app` → `ditto` 覆盖 → **`xattr -dr com.apple.quarantine`** → `open` 重启;用 `/usr/bin/hdiutil` 挂 DMG;目录 `SpaceDesign/Updates`、`SpaceDesign-Updater`;更新源可用 `SPACEPROTO_UPDATE_FEED` 覆盖。
- 结论:**独立分发 + 自更新去隔离**,与 App Store 无关,信任链完全依赖更新源。`[推导]`

## 3. 模块地图 `[观察]`

单一 Swift 模块 `SpaceProto`,约 9,215 个符号(约 5,503 个函数)。按职责分组:

| 组 | 关键类型 |
|---|---|
| 应用骨架 | `AppDelegate`、`AppModel`、`MainWindowController`、`SettingsWindow`、`AgentsWindow`、`Updater` |
| 内容模型/存储 | `ProtoStore`、`DocStore`、`StyleCard`、`ProtoItem`/`ProtoPage`、`DocItem`/`DocTemplate`、`ForkSource`、`CaseInsightStore` |
| 网页/捕获 | `BrowserCaptureDriver`、`InspirationBrowserDriver`、`HostedWebView`、`HostedForkWebView`、`HTMLPreviewView`、`DocImageScheme`、`FaviconCache` |
| 灵感流 | `InspirationFeedStore`、`ShowcaseMediaCache` |
| Agent 集成 | `MCPAgentMonitor`、`MCPSessionLog`、`MCPAgentConfig`、`AgentLaunch`(内嵌脚本) |
| AI | `LLM.complete(system:user:images:maxTokens:)`、`AISettings.Provider` |
| 设计质量 | `LintReport`/`LintFinding`/`Severity`、`DesignCommentStore`、`BenchmarkPreview`、`ExtractedStyleSample`、`DesignSkillStars`/`DesignSkillCategory` |
| 商业 | `Entitlement`、`LicenseCode`(Info/Edition)、`LicenseAPI`、`CheckoutModel`、`PaywallTrigger`、`TrialHint` |
| 系统 | `FolderWatcher`(FSEvents)、`ClipboardImagePaste`、`PrototypeTextEditor`、`VideoPlaybackLimiter`、`CardShots`、`ToolIconStore`、`SkillAvatarStore` |

## 4. 信息架构与页面(31 View + 43 组件)`[观察]`

主窗口 `MainRootView` + `MainWindowController`,左侧 `AppSidebar`,四个一级页面(字符串顺序 `featured / myStyles / create / docs`):

| 一级页面 | 类型 | 职责 |
|---|---|---|
| `FeaturedView` | View | 精选/灵感流(InspirationFeedStore) |
| `MyStylesView` | View | 我的风格卡(StyleCard) |
| `CreateProtoView` | View | 创建原型(Agent 生成 / 风格 mix 入口) |
| `DocsView` | View | 文档(PRD / DocItem / DocTemplate) |

- 独立窗口:`SettingsView`(7 tab:`anthropic / openai / general / pro / ai / push / browser`)、`ConnectAgentsView`(AgentsWindow)、`PaywallView`(+`TrialHint`)。
- 模态/浮层:`InteractiveWebCaptureSheet`、`ForkBrowserSheet`、`StyleZoomSheet`、`AIKeySheet`、`RegionSelectOverlay`。
- 详情/面板:`DetailTopBar`、`DesignShowcaseDetailPane`、`DesignShowcaseSection`、`CaseInsightPanel`、`ForkPanel`、`StyleMixPanel`、`ShotTray`、`PageTabs`、`PlatformBadge`。
- 组件层:`StudioButton`/`StudioPillButton`/`StudioChipBar`/`StudioSection`/`StudioDivider`、`GraySegmented`、`DeviceFramedPreview`(iPhone mockup)、`LintBadge`、`AgentRow`/`AgentIcon`/`AgentOpenMenuItems`/`AgentCopyButton`、`ExtensionInstallGuide`、`UpdateButton`、`TrialHint`、`SpaceDesignWordmark`。

**对 Labs Design 的启示**:四段式(资产→风格→生产→文档)+ 独立设置/Agent/付费窗口,是"容器型"工作台的信息架构;它缺 **捕获** 与 **多目标导出** 两个一级入口——这恰好是三个源项目的长项,所以 Labs Design 扩为六段(见 05)。

## 5. Agent / MCP 集成 `[观察]`

- 以 stdio MCP 服务器形式暴露自身:配置片段 `[mcp_servers.spacedesign]`、`command = "…"; args = ["--mcp"]`;对 Agent 的自述为 "SpaceDesign MCP stdio"。
- 工具面(从工具描述文本还原):`create_prototype`(HTML;参数含平台 web/app/PPT/小程序、style、mix、坐标 X/Y/Z)、`revise_prototype`、`add_page`、`create_doc`(PRD/Markdown `doc.md`)、`get_element`、`get_style`、`list_styles`。
- 工具语义片段:区块相对坐标、`##` 标题指令、`DESIGN.md`、slug(如 `linear`)、分类 `all / mine / builtin`。
- 探测本机 Agent 安装(用于"连接"按钮):`~/.local/bin/claude`、`@anthropic-ai/claude-code`、`/Applications/Claude.app`、`Codex.app`、`Cursor.app`、`DoubaoWork.app`、`DeepSeek Harness.app`、`Antigravity.app`、`WorkBuddy.app`、`Visual Studio Code.app`、`~/.gemini/settings.json`、`~/.config/opencode`、`~/.claude.json`、`~/.qwen/settings.json`。
- 内嵌 `AgentLaunch` zsh 脚本:`#!/bin/zsh -l` → `cd ~` → 补 PATH(`~/.local/bin:/opt/homebrew/bin:/usr/local/bin`)→ `exec` 终端。
- 结论:`[推导]` 产品定位是"设计容器 + Agent 工具面",而非自己训练模型;AI 生成交给本机 Agent/云端 API。

## 6. 商业与 License `[观察]`+`[推导]`

- 序列号前缀 `SD1-`;载荷字段 `edition(lifetime|subscription) / issued / expiry / serial / 签名`;错误 `badFormat / badSignature / expired / used`。
- 签名:**CryptoKit `Curve25519.Signing`(Ed25519)**;`License.swift` 保留 `publicKeyBase64`;Keychain 条目 `dev.space.SpaceDesign.license-signing`。
- 服务端:`https://design.konge.space/`(备用 `https://space-design-3lf.pages.dev/`),接口 `api/license/activate`、`api/license/status`、`api/license/release`。
- 设备指纹:IOKit `IOPlatformExpertDevice`,前缀 `spacedesign-device:`;可用 `SPACEPROTO_DEVICE_ID` 覆盖。
- 本地缓存:UserDefaults `license.lastVerify`;`entitlement.json` / `.entitlement.json`。
- 反汇编 `AppModel.verifyLicense(force:)`(`0x100034f0c`):`Entitlement.isPro` → 读 `license.lastVerify` → `now - lastVerify` 与 **600.0 秒**(常量位型 `0x4082C00000000000`)比较,未过期直接返回;否则异步刷新远端状态并回写时间戳。
- 发行版残留 CLI:`--license-keygen`、`--license-export-key`、`--license-verify`、`--mcp`、`--mcp-disconnect`、`--export-extension`、`--dump-doc-editor`;测试钩子 `spaceproto-selftest-*`、`SPACEPROTO_ROOT`、`SPACEPROTO_ACTIVATE`。
- 结论:`[推导]` 存在本地签发/校验路径与开发残留,正版校验有被绕过的理论面;Labs Design **不复制**该体系。

## 7. 网络与内容 `[观察]`

| 用途 | 端点 |
|---|---|
| AI | `https://api.deepseek.com/v1`、`https://api.anthropic.com`(支持自定义 BaseURL) |
| 灵感流 | `https://pub-325bddd3e16a47439141ff316ce3df95.r2.dev/feed.json`;覆盖项 `SPACEDESIGN_INSPIRATION_FEED` / `SpaceDesign.InspirationFeedURL` |
| 图片占位 | `picsum.photos` |
| 文档推送 | 飞书(`lark-cli`: `npm i -g @larksuite/cli`、`lark-cli auth login`、`lark-cli docs +create`)、钉钉文档、腾讯文档、自定义 webhook/脚本(`push-custom.sh "{file}" "{title}"`) |
| 设计参考 | Stripe / Vercel / Supabase / Figma / Raycast / Notion / Tesla / SpaceX / Nike 等 |
| Skills 库 | anthropics/skills、emilkowalski/skills、gsap-skills、LottieFiles、MengTo/Skills、threejs-skills、ui-ux-pro-max、taste-skill、hallmark、anti-slop、impeccable 等 GitHub 仓库 |

另外内置**中文设计规则语料**(直接投喂 Agent 的约束,数百条),例如:
"不要装饰性渐变和花哨阴影"、"按钮圆角保持 4px"、"金额使用 tabular-nums"、"红色只用于折扣和售罄"、"标题全大写、窄体、行距紧"、"禁止超过 12px 的夸张大圆角"。

**对 Labs Design 的启示**:这套"风格 = 语料化规则 + 参考资产"的做法,等价于我们 `StyleCard` 要做的事(见 04/05);灵感流用静态 JSON + R2 托管,是最便宜的内容运营方式,可直接借鉴。

## 8. 本机运行痕迹 `[观察]`

- UserDefaults(`dev.space.SpaceDesign.plist`):`NSWindow Frame SpaceDesignMain`、`ai.hasKey.anthropic = 0`、`seen.done:/Users/guojing/Documents/SpaceDesign.ready = 1`。
- 缓存:`~/Library/Caches/dev.space.SpaceDesign/`(WebKit NetworkCache、fsCachedData 116 项、Cache.db)。
- 说明:应用被真实运行过;本轮分析未启动它。

## 9. 对 Labs Design 的取舍(核心结论)

| SpaceDesign 的做法 | Labs Design | 理由 |
|---|---|---|
| 四段式 IA(Featured/MyStyles/Create/Docs) | **借鉴**,扩为六段(+Capture +Export) | 容器心智成立,但缺捕获与多导出 |
| StyleCard 概念 | **借鉴** | 与 design-canvas tokens、canvas-platform 品牌底座天然同构 |
| 捕获浮层 + 设备框预览 | **借鉴** | 与 web-to-figma 抓取能力吻合 |
| Agent/MCP 面板与"连接本机 Agent" | **借鉴**,但只做"检测+说明+复制配置" | 不代用户安装、不静默改配置 |
| 设置分 tab + AI Key/模型选择 | **借鉴** | 三家源项目配置项可合并 |
| 中文设计规则语料 | **借鉴线索**,自建 StyleCard 语料 | 规则与 token 绑定更有用 |
| SwiftUI 原生壳 | **不借** | 三项目均为 Web/Electron,重写不可接受 |
| License 激活 / Paywall / 试用 | **不借** | 内部工具,无商业校验需求 |
| 自更新去隔离 / ATS 全放开 | **不借** | 安全红线(见 AGENTS.md) |
| 35 MB 单二进制 | **不借** | 需要插件化、可测试、可并行开发 |

## 10. 局限与未决项 `[未决]`

1. Ghidra/Hopper 深度反编译未完成(universal Mach-O 导入限制 + headless 超时),**无全局伪代码**;结论来自符号/字符串/脚本与局部反汇编。
2. 未做运行时网络与文件观测;上述端点均为静态证据。
3. 内置的"SQL 后台/结账/航班轨道"等 HTML 页面判定为**风格卡/展示样例**,未逐页验证。
4. Ed25519 私钥是否随包分发未证实;`--license-keygen` 的可用性未实测。
5. 设置页 7 个 tab 的具体字段清单未逐一还原(仅得 tab 名与部分键名)。

## 附:证据锚点

- 类名清单:`_TtC10SpaceProto*`(strings 0x3dbfbc 起)
- `verifyLicense`:`0x100034f0c`(600 s 常量)
- License 字段/错误:`0x3bc330`
- `SD1-` / `SpaceDesign Pro`:`0x3df…`
- MCP 工具描述:`0x42b250`–`0x42c000`;AgentLaunch 脚本起点 `0x42b250`
- 更新脚本:`0x45d9a0`
- 灵感流/环境变量:`0x423560`
- Ed25519 符号:`_$s9CryptoKit10Curve25519O7SigningO…`
