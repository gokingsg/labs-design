---
version: alpha
name: "ElevenLabs 柔光声波官网"
description: "安静的编辑式官网：浅灰画布、暖近黑文字、衬线标题，品牌情绪来自缓慢漂移的粉彩渐变光球和声波。"
colors:
  primary: "#292524"
  primaryText: "#FFFFFF"
  secondary: "#C4B5FD"
  background: "#F5F5F5"
  surface: "#FFFFFF"
  surfaceMuted: "#FAFAFA"
  sidebar: "#F5F5F5"
  text: "#0C0A09"
  textSecondary: "#5F5A55"
  border: "#E7E5E4"
  success: "#15803D"
  warning: "#B45309"
  danger: "#B91C1C"
typography:
  h1:
    fontFamily: "Georgia, 'Songti SC', 'STSong', 'Noto Serif SC', serif"
    fontSize: "30px"
    fontWeight: "400"
    lineHeight: "1.25"
  h2:
    fontFamily: "'Inter', -apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "400"
    lineHeight: "1.4"
  body:
    fontFamily: "'Inter', -apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "400"
    lineHeight: "1.6"
  caption:
    fontFamily: "'Inter', -apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "12px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "18px"
  lg: "48px"
components:
  page:
    layout: "dm-elevenlabs"
    headingStyle: "editorial-serif"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "9999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 1px 2px rgba(12,10,9,0.06)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://elevenlabs.io)（MIT）
- **布局骨架**：柔光声波官网（`layout: dm-elevenlabs`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `9999px`，卡片圆角 `16px`
- **整体气质**：柔和、安静、带点诗意。颜色来自漂浮的粉彩光，而不是按钮；标题像杂志一样用衬线体。
- **版式要点**：细线顶栏 + 衬线大标题和胶囊按钮 + 漂移的粉彩光球 + 声波播放卡 + 白底声音卡片列表。

## 2. 色彩角色与层级规则

- **主色（Primary `#292524`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#C4B5FD` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F5F5F5`，侧栏底色 `#F5F5F5`，卡片表面 `#FFFFFF`，填充浅层 `#FAFAFA`，边框使用 `1px solid #E7E5E4`。
- **文字与语义色**：主文字 `#0C0A09`，辅助文字 `#5F5A55`，成功 `#15803D`、提醒 `#B45309`、危险 `#B91C1C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`'Inter', -apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif`，标题性格为「人文衬线标题」。
- **字号与行高**：正文基准 `16px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 颜色只来自粉彩光球，界面本身保持黑白灰
- 标题用衬线体、常规字重
- 卡片只用极细描边
- 按钮用黑色胶囊
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-elevenlabs`）与按钮圆角（`9999px`）。