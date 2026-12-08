---
version: alpha
name: "Raycast 绯红效率官网"
description: "参考 Raycast 官网的效率工具展示规范：深炭黑背景、顶部绯红聚光光晕与可交互命令面板/扩展动效卡片。"
colors:
  primary: "#E11D48"
  primaryText: "#FFFFFF"
  secondary: "#F97316"
  background: "#0B0B0E"
  surface: "#141419"
  surfaceMuted: "#1E1E26"
  sidebar: "#101014"
  text: "#F8FAFC"
  textSecondary: "#A1A1AA"
  border: "#272732"
  success: "#22C55E"
  warning: "#F59E0B"
  danger: "#FB7185"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "700"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "700"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "12px"
  lg: "18px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "28px"
components:
  page:
    layout: "site-raycast"
    headingStyle: "tight-display"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "10px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 24px 60px rgba(0,0,0,0.55)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Raycast Site](https://www.raycast.com)（CC0 / 自有提炼）
- **布局骨架**：绯红效率官网（`layout: site-raycast`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `10px`，卡片圆角 `18px`
- **整体气质**：冷峻聚焦、极客手感十足。深黑背景上以绯红与暖橙聚光烘托 ⌘K 命令面板和扩展插件流动卡片。
- **版式要点**：半透明顶栏 + 绯红聚光大标题 + 下方动态 ⌘K 命令高亮演示卡、扩展跑马灯卡与快捷键响应卡。

## 2. 色彩角色与层级规则

- **主色（Primary `#E11D48`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#F97316` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#0B0B0E`，侧栏底色 `#101014`，卡片表面 `#141419`，填充浅层 `#1E1E26`，边框使用 `1px solid #272732`。
- **文字与语义色**：主文字 `#F8FAFC`，辅助文字 `#A1A1AA`，成功 `#22C55E`、提醒 `#F59E0B`、危险 `#FB7185`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 绯红主色保持克制，用于主按钮、聚光光晕与当前聚焦命令项
- 快捷键标签统一使用等宽字体与微浮起键帽描边
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-raycast`）与按钮圆角（`10px`）。