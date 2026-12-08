---
version: alpha
name: "Superhuman 靛紫极速官网"
description: "效率工具官网：深靛夜空首屏带紫色大气光和快捷键演示，下方是暖白底、暖灰字的安静内容区。"
colors:
  primary: "#1B1938"
  primaryText: "#FFFFFF"
  secondary: "#C9B4FA"
  background: "#FFFFFF"
  surface: "#FAFAF8"
  surfaceMuted: "#F2F0EC"
  sidebar: "#1B1938"
  text: "#292827"
  textSecondary: "#6E6B68"
  border: "#E8E4DD"
  success: "#15803D"
  warning: "#B45309"
  danger: "#B91C1C"
typography:
  h1:
    fontFamily: "Georgia, 'Songti SC', 'STSong', 'Noto Serif SC', serif"
    fontSize: "30px"
    fontWeight: "600"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "600"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "400"
    lineHeight: "1.55"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "8px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "18px"
  lg: "44px"
components:
  page:
    layout: "dm-superhuman"
    headingStyle: "editorial-serif"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "8px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 18px 40px rgba(27,25,56,0.14)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://superhuman.com)（MIT）
- **布局骨架**：靛紫极速官网（`layout: dm-superhuman`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `8px`，卡片圆角 `12px`
- **整体气质**：高级又迅速。首屏像傍晚的天空一样深邃，快捷键一个接一个亮起；往下是安静、暖白的阅读区。
- **版式要点**：深靛首屏（紫色光雾、衬线大标题、快捷键键帽动画、收件箱卡片）+ 暖白内容区三列特性。

## 2. 色彩角色与层级规则

- **主色（Primary `#1B1938`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#C9B4FA` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#1B1938`，卡片表面 `#FAFAF8`，填充浅层 `#F2F0EC`，边框使用 `1px solid #E8E4DD`。
- **文字与语义色**：主文字 `#292827`，辅助文字 `#6E6B68`，成功 `#15803D`、提醒 `#B45309`、危险 `#B91C1C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif`，标题性格为「人文衬线标题」。
- **字号与行高**：正文基准 `16px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 首屏深靛、内容区暖白，两段对比分明
- 强调色只用淡紫，不要高饱和色
- 快捷键用键帽样式展示
- 正文用暖灰，不用纯黑
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-superhuman`）与按钮圆角（`8px`）。