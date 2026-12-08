---
version: alpha
name: "NutUI 零售交易小程序"
description: "面向零售与交易类小程序的组件视觉规范，突出商品价格、优惠标签与加购结算闭环。"
colors:
  primary: "#CF1322"
  primaryText: "#FFFFFF"
  secondary: "#FA8C16"
  background: "#F7F8FA"
  surface: "#FFFFFF"
  surfaceMuted: "#FFF1F0"
  sidebar: "#FFFFFF"
  text: "#1A1A1A"
  textSecondary: "#666666"
  border: "#EBEDF0"
  success: "#1890FF"
  warning: "#FA8C16"
  danger: "#CF1322"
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
    fontSize: "14px"
    fontWeight: "400"
    lineHeight: "1.55"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "12px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "miniapp-commerce"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 3px 12px rgba(0,0,0,0.05)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：[NutUI Open Source](https://nutui.jd.com)（MIT）
- **布局骨架**：零售双列瀑布流（`layout: miniapp-commerce`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：直接、醒目、行动导向。大圆角双列商品卡配醒目价格数字和红色圆形加购按钮，转化路径一眼清晰。
- **版式要点**：搜索栏 + 限时活动横幅 + 双列商品瀑布流 + 吸底合计与结算条。

## 2. 色彩角色与层级规则

- **主色（Primary `#CF1322`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#FA8C16` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F7F8FA`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#FFF1F0`，边框使用 `1px solid #EBEDF0`。
- **文字与语义色**：主文字 `#1A1A1A`，辅助文字 `#666666`，成功 `#1890FF`、提醒 `#FA8C16`、危险 `#CF1322`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 红色仅用于价格、加购和结算按钮，大背景保持干净的 `#F7F8FA`
- 价格与件数一律开启等宽对齐（tabular-nums）
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-commerce`）与按钮圆角（`999px`）。