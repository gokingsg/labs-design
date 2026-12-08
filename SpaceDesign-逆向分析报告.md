# SpaceDesign.app 逆向分析报告

> 目标:`/Applications/SpaceDesign.app`(v1.2.5 / build 46,bundle id `dev.space.SpaceDesign`,min macOS 14.0)
> 方法:REA(Mach-O 元数据、Swift 符号 demangle、字符串/内嵌脚本提取、关键函数反汇编)+ 本机运行痕迹(未启动应用)
> 二进制 SHA-256:`b84104d94dc900a104ff4660298ef5b1dacba5006ff0d44b56d191d83663e710`(universal;arm64 切片 `d078325e3ee095a7b8d3d7fa0d63198d62c252996d0f018d880bcec13411a498`)
> UUID:`3C273F66-6F77-3C9D-8B78-59A4FF023EA9`

---

## 1. 一句话结论

SpaceDesign 是一个**面向中文设计语境的 AI 原型/设计工作台**:它把本机已安装的 AI Agent(Claude Code、Codex、Cursor、DoubaoWork、DeepSeek Harness、Antigravity、WorkBuddy、VS Code、Qwen 等)探测出来,通过 **MCP(stdio)把自己注册为 `spacedesign` 服务器**,让 Agent 调用 `create_prototype / revise_prototype / add_page / create_doc / get_element / get_style / list_styles` 等工具生成 HTML 原型与 PRD 文档;应用本身负责浏览/捕获网页灵感、风格卡(Style Card)、设计规范(Lint)、文档推送(飞书等)以及商业 License 激活。

## 2. 目标概况

| 项 | 值 |
|---|---|
| 格式 | Mach-O universal(x86_64 + arm64),arm64 切片 17,547,232 字节 |
| 构建 | `platform=MACOS, minos=14.0, sdk=26.1, LD=1230.1`(较新 Xcode 工具链) |
| 签名 | ad-hoc 签名(`dev.space.SpaceDesign`),无 Team ID、无时间戳、**未开启 Hardened Runtime**、无 entitlements |
| 依赖 | Foundation / AppKit / **SwiftUI** / **WebKit** / AVFoundation / **CryptoKit** / Security / IOKit / Combine / CoreTransferable + Swift 运行时库 |
| 资源 | 除 AppIcon.icns 外**全部内容编译进单一可执行文件**(无 .lproj、无外部脚本包) |
| 类/符号规模 | `SpaceProto` 模块约 9,215 个 Swift 符号(其中 ~5,503 个函数) |

## 3. 架构与模块(JM 符号还原)

- **应用骨架**:`AppDelegate`、`AppModel`、`MainWindowController`、`SettingsWindow`、`PaywallView`、`AgentsWindow`
- **数据模型/存储**:`ProtoStore`、`DocStore`、`StyleCard`、`ProtoItem`/`ProtoPage`、`DocItem`/`DocTemplate`、`ForkSource`、`CaseInsightStore`
- **网页/捕获**:`BrowserCaptureDriver`(`capture(WKWebView)` → `ExtractedStyleSample` + PNG + HTML)、`HostedWebView`/`HostedForkWebView`、`HTMLPreviewView`、`DocImageScheme`、`InspirationBrowserDriver`、`FaviconCache`
- **灵感流**:`InspirationFeedStore`(远程 feed)
- **Agent 集成**:`MCPAgentMonitor`、`MCPSessionLog`、`MCPAgentConfig`、`AgentLaunch` 脚本
- **AI**:`LLM.complete(system:user:images:maxTokens:)`(支持带图多模态)、`AISettings.Provider`
- **质量/设计**:`LintReport`/`LintFinding`/`Severity`、`DesignCommentStore`(设计评论)、`BenchmarkPreview`(风格基准页)、`DesignSkillStars`、`DesignSkillCategory`、`ExtractedStyleSample`
- **商业**:`Entitlement`、`LicenseCode`(Info/Edition)、`LicenseAPI`、`CheckoutModel`、`PaywallTrigger`、`TrialHint`、`Updater`
- **系统**:`FolderWatcher`(FSEvents)、`ClipboardImagePaste`、`PrototypeTextEditor`、`VideoPlaybackLimiter`、`CardShots`、`ToolIconStore`、`SkillAvatarStore`、`ShowcaseMediaCache`

### 3.1 页面与信息架构(静态还原,31 个 View + 43 个组件)

主窗口(`MainRootView` + `MainWindowController`),左侧 `AppSidebar`)下含四个一级页面(对应早期字符串 `featured / myStyles / create / docs`):

| 一级页面 | 证据类型 | 说明 |
|---|---|---|
| `FeaturedView` | View | 精选/灵感流(接 InspirationFeedStore 远程 feed) |
| `MyStylesView` | View | 我的风格卡(StyleCard) |
| `CreateProtoView` | View | 创建原型(Agent 生成/风格 mix 入口) |
| `DocsView` | View | 文档(PRD / DocItem / DocTemplate) |

- **详情/面板层**:`DetailTopBar`、`DesignShowcaseDetailPane`、`DesignShowcaseSection`、`CaseInsightPanel`、`ForkPanel`、`StyleMixPanel`、`PageTabs`、`PlatformBadge`、`ShotTray`、`PageTabs`
- **独立窗口**:`SettingsView`(7 个 tab:`anthropic / openai / general / pro / ai / push / browser`)、`ConnectAgentsView`(AgentsWindow,Agent 连接状态)、`PaywallView`(付费墙,含 `TrialHint`)
- **模态/浮层**:`InteractiveWebCaptureSheet`(网页捕获)、`ForkBrowserSheet`、`StyleZoomSheet`、`AIKeySheet`(AI Key 填写)、`RegionSelectOverlay`(区域框选)
- **画廊/卡片**:`DesignMDGalleryCard`/`DesignMDShowcaseView`、`DesignShowcaseCard`、`DesignSkillCard`/`DesignSkillTabsBar`、`ElementGalleryCard`/`ElementShowcaseCard`、`DesignToolCard`、`ToolTabsBar`、`StyleCardPicker`
- **组件层**:`StudioButton`/`StudioPillButton`/`StudioChipBar`/`StudioSection`/`StudioDivider`、`GraySegmented`、`DeviceFramedPreview`(iPhone mockup)、`LocalizedMark`/`SpaceDesignWordmark`、`LintBadge`、`AgentRow`/`AgentIcon`/`AgentOpenMenuItems`/`AgentCopyButton`、`ExtensionInstallGuide`、`UpdateButton`、`WriterWaitingLabel`

## 4. 关键机制

### 4.1 AI Agent 集成(MCP)
- 在二进制中可读出针对 Agent 的接入说明片段:`SpaceDesign MCP stdio … --mcp`,并要求写入 `[mcp_servers.spacedesign]`(`command = "…"; args = ["--mcp"]`)。
- 探测路径包括:`~/.local/bin/claude`、`@anthropic-ai/claude-code`、`/Applications/Claude.app`、`Codex.app`、`Cursor.app`、`DoubaoWork.app`、`DeepSeek Harness.app`、`Antigravity.app`、`WorkBuddy.app`、`Visual Studio Code.app`、`~/.gemini/settings.json`、`~/.config/opencode`、`~/.claude.json`、`~/.qwen/settings.json`。
- 通过内嵌 `AgentLaunch` zsh 脚本在 Terminal.app 中拉起 Agent:
  `#!/bin/zsh -l` → `cd ~` → `export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"` → `exec` 终端。
- MCP 工具面(从描述文本还原):`create_prototype`(HTML,支持 style/mix/skill、坐标 X/Y/Z、平台 web/app/PPT/小程序)、`revise_prototype`、`add_page`、`create_doc`(PRD/Markdown/`doc.md`)、`get_element`、`get_style`、`list_styles`;文档里还提到 `DESIGN.md`、slug、分类 all/mine/builtin。

### 4.2 License / 付费体系
- 序列号前缀 `SD1-`;载荷字段:`edition`(lifetime / subscription)、`issued`、`expiry`、`serial`、签名;错误类型:`badFormat` / `badSignature` / `expired` / `used`。
- 签名算法:**CryptoKit `Curve25519.Signing`(Ed25519)**,`License.swift` 中保留 `publicKeyBase64`;Keychain 服务名 `dev.space.SpaceDesign.license-signing`。
- 服务端:`https://design.konge.space/`(备用 Cloudflare Pages:`https://space-design-3lf.pages.dev/`),接口 `api/license/activate`、`api/license/status`、`api/license/release`;设备指纹来自 IOKit `IOPlatformExpertDevice`(`spacedesign-device:` 前缀),可用环境变量 `SPACEPROTO_DEVICE_ID` 覆盖。
- 本地缓存:UserDefaults `license.lastVerify`、`entitlement.json`/`.entitlement.json`。
- 反汇编 `AppModel.verifyLicense(force:) @0x100034f0c` 证实:先 `Entitlement.isPro`,再用 `license.lastVerify` 做 **600 秒** 缓存(`now - lastVerify < 600` 则免检),超时或 `force` 才走远端。
- 发行版二进制中残留开发用 CLI:`--license-keygen`、`--license-export-key`、`--license-verify`、`--mcp`、`--mcp-disconnect`、`--export-extension`、`--dump-doc-editor`,以及 `spaceproto-selftest-*`、`SPACEPROTO_ROOT`、`SPACEPROTO_ACTIVATE` 等测试钩子。

### 4.3 网络与内容
- AI:`https://api.deepseek.com/v1`、`https://api.anthropic.com`(OpenAI 兼容/自填 BaseURL 的 “Custom” Provider)。
- 灵感流:`https://pub-325bddd3e16a47439141ff316ce3df95.r2.dev/feed.json`(Cloudflare R2),可被 `SPACEDESIGN_INSPIRATION_FEED` / 默认项 `SpaceDesign.InspirationFeedURL` 覆盖。
- 图片占位:`picsum.photos`;设计参考链接:Stripe / Vercel / Supabase / Tesla / SpaceX / Nike / Figma / Raycast / Notion / Perplexity / ElevenLabs 等。
- 设计 Skills 库(内置 GitHub 链接):`anthropics/skills`(frontend-design、canvas-design、algorithmic-art)、emilkowalski/skills(appLE-design、animate、gestures)、gsap-skills、LottieFiles/motion-design-skill、MengTo/Skills、threejs shaders、ui-ux-pro-max、taste-skill、hallmark、anti-slop、impeccable 等。
- 国产设计体系参考:Ant Design、Arco、TDesign、NutUI、Vant、Semi、少数派。
- 内置中文设计规则库(直接投喂 Agent 的约束),例如:“不要装饰性渐变和花哨阴影”“按钮圆角保持 4px”“金额使用 tabular-nums”“红色只用于折扣和售罄”“禁止使用超过 12px 的夸张大圆角”等数百条。

### 4.4 文档推送
`FeishuPush` + `lark-cli`(`npm i -g @larksuite/cli`、`lark-cli auth login`、`lark-cli docs +create`),另支持 `webhook`、`dingdoc`、`tencentdoc`、`custom`(自定义脚本 `~/Library/Application Support/SpaceDesign/push-custom.sh "{file}" "{title}"`);`SPACEPROTO_FEISHU_DRYRUN` 为演练开关。

### 4.5 自动更新
内嵌 `/bin/bash` 更新脚本:等待旧进程退出 → 备份为 `*.updating-old.app` → `ditto` 覆盖 → **`xattr -dr com.apple.quarantine`** 去隔离 → 重启;使用 `/usr/bin/hdiutil` 挂载 DMG,临时目录 `SpaceDesign-Updater` / `SpaceDesign/Updates`,更新源可用 `SPACEPROTO_UPDATE_FEED` 覆盖。

## 5. 安全与合规观察

1. **ATS 全局放开**:`NSAppTransportSecurity → NSAllowsArbitraryLoads = true`,允许任意明文 HTTP。
2. **更新器主动剥离 Gatekeeper 隔离属性**(`xattr -dr com.apple.quarantine`),自更新链路可信度完全依赖其下载源。
3. **ad-hoc 签名、无 Hardened Runtime、无 notarization 证据**:与 App Store 分发无关,属独立分发,需用户自行信任。
4. **发行版携带 license 生成/校验 CLI 与 Ed25519 私钥相关 Keychain 条目名**:私钥是否随包分发未证实(反汇编未完成),但 `--license-keygen` 的存在意味着本地可自行签发测试 License,存在绕过正版校验的潜在面。
5. **以 MCP 形式执行 Agent 工具**:`create_prototype` 等会写 HTML/文档到磁盘并由 Agent 间接驱动,属可信边界内的高权限集成,需注意 Prompt 注入面。

## 6. 局限与未决项

- 深度反编译(Ghidra/Hopper)因 universal Mach-O 架构限制与 headless 导入超时**未能完成**;本报告基于 Mach-O 元数据、符号 demangle、字符串/脚本提取与 `verifyLicense` 等关键函数**定向反汇编**,未见全局伪代码。
- 未启动应用,无运行时网络/文件行为观测;上述网络端点与文件路径均为静态证据。
- 内置 HTML"SQL 后台/结账/航班轨道"等页面判定为**风格卡/展示样例**(inferred),未逐页验证。
- 私钥是否内嵌、远端校验的签名校验细节未闭环。

## 7. 附:证据锚点

- 类清单:`_TtC10SpaceProto*`(strings 偏移 0x3dbfbc 起)
- `verifyLicense` 反汇编:`0x100034f0c`(600s 缓存常量 `0x4082C00000000000` = 600.0)
- License 错误/字段:`0x3bc330`(LicenseCode/LicenseError/Edition)
- `SD1-` 与署名:`0x3df…`(SD1- / SpaceDesign Pro / checkmark.seal.fill)
- MCP 工具描述:`0x42b250`–`0x42c000`
- 更新脚本:`0x45d9a0`;AgentLaunch 脚本:`0x42b250`
- 灵感流/环境变量:`0x423560`(feed.json / SPACEDESIGN_INSPIRATION_FEED)
- Embedding 的 Ed25519 符号:`_$s9CryptoKit10Curve25519O7SigningO…`
