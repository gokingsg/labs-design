---
version: alpha
name: "Notion 暖白笔记清单 APP"
description: "以文字与块级内容为核心的极简笔记移动应用规范，去卡片壳、重留白与阅读秩序。"
colors:
  primary: "#2F3437"
  primaryText: "#FFFFFF"
  secondary: "#C9533C"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F6F3"
  sidebar: "#F7F6F3"
  text: "#2F3437"
  textSecondary: "#787774"
  border: "#ECEBE7"
  success: "#2B7A55"
  warning: "#B45309"
  danger: "#C9533C"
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
    fontSize: "14.5px"
    fontWeight: "400"
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "6px"
  lg: "8px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-notes"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "6px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Notion 移动端文档美学](https://www.notion.com)（CC0 / 自有提炼）
- **布局骨架**：暖白块级笔记流（`layout: app-notes`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `6px`，卡片圆角 `8px`
- **整体气质**：安静、零压迫、内容第一。通篇白底配 `#F7F6F3` 暖灰提示块和清晰分割线，像打开一本干净的纸质手账。
- **版式要点**：顶部面包屑 + 大字号页面标题 + 暖灰 Callout 块 + 可勾选清单 + 子页面入口 + 极简 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#2F3437`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#C9533C` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#F7F6F3`，卡片表面 `#FFFFFF`，填充浅层 `#F7F6F3`，边框使用 `1px solid #ECEBE7`。
- **文字与语义色**：主文字 `#2F3437`，辅助文字 `#787774`，成功 `#2B7A55`、提醒 `#B45309`、危险 `#C9533C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14.5px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要给每段文字都套厚重阴影卡片，尽量用暖灰底块和细横线分区
- 禁用高饱和糖果色按钮，主操作保持墨黑克制
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-notes`）与按钮圆角（`6px`）。