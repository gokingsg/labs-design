---
version: alpha
name: "Supabase 暗黑绿开发者台"
description: "面向开发者工具与数据基础设施的深色单强调色规范，深炭黑底面配高对比翡翠绿。"
colors:
  primary: "#3ECF8E"
  primaryText: "#0A0A0A"
  secondary: "#38BDF8"
  background: "#121212"
  surface: "#1C1C1C"
  surfaceMuted: "#242424"
  sidebar: "#161616"
  text: "#EDEDED"
  textSecondary: "#A0A0A0"
  border: "#2E2E2E"
  success: "#3ECF8E"
  warning: "#F59E0B"
  danger: "#EF4444"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "20px"
    fontWeight: "600"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "600"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: "400"
    lineHeight: "1.55"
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
  md: "16px"
  lg: "22px"
components:
  page:
    layout: "web-dark-emerald"
    headingStyle: "compact-ui"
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

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Supabase 开发者平台](https://supabase.com)（CC0 / 自有提炼）
- **布局骨架**：暗黑绿开发者台（`layout: web-dark-emerald`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `6px`，卡片圆角 `8px`
- **整体气质**：硬核、冷静、低疲劳。暗色界面里只用 `#3ECF8E` 一种品牌绿点亮主按钮、SQL 关键词与在线状态。
- **版式要点**：深灰侧栏数据表导航 + 实时指标条 + 等宽 SQL 编辑器与结果表格。

## 2. 色彩角色与层级规则

- **主色（Primary `#3ECF8E`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#0A0A0A`。次强调色 `#38BDF8` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#121212`，侧栏底色 `#161616`，卡片表面 `#1C1C1C`，填充浅层 `#242424`，边框使用 `1px solid #2E2E2E`。
- **文字与语义色**：主文字 `#EDEDED`，辅助文字 `#A0A0A0`，成功 `#3ECF8E`、提醒 `#F59E0B`、危险 `#EF4444`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `13.5px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 翡翠绿主按钮必须搭配深黑文字 `#0A0A0A`，不要放白字导致对比度不足
- 暗色表面靠 1px `#2E2E2E` 细边分隔，不用重投影
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`web-dark-emerald`）与按钮圆角（`6px`）。