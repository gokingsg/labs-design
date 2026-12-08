---
version: alpha
name: "极简黑白服务小程序"
description: "去品牌色干扰的黑白极简预约小程序规范，依靠字重反差与留白塑造高级门店感。"
colors:
  primary: "#111827"
  primaryText: "#FFFFFF"
  secondary: "#52525B"
  background: "#FAFAFA"
  surface: "#FFFFFF"
  surfaceMuted: "#F4F4F5"
  sidebar: "#FFFFFF"
  text: "#09090B"
  textSecondary: "#52525B"
  border: "#E4E4E7"
  success: "#15803D"
  warning: "#B45309"
  danger: "#B91C1C"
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
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "8px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "20px"
components:
  page:
    layout: "miniapp-booking"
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
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：[参考 Cal.com 与精品生活方式门店](https://cal.com)（CC0 / 自有提炼）
- **布局骨架**：门店时段预约流（`layout: miniapp-booking`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `12px`
- **整体气质**：克制、现代、画册感。用 `#111827` 炭黑实心按钮取代彩色按钮，日期与场次选择一目了然。
- **版式要点**：顶部大标题 + 5 日日期横向选择 + 1px 细线场次卡片 + 底部单颗深黑胶囊预约按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#111827`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#52525B` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FAFAFA`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F4F4F5`，边框使用 `1px solid #E4E4E7`。
- **文字与语义色**：主文字 `#09090B`，辅助文字 `#52525B`，成功 `#15803D`、提醒 `#B45309`、危险 `#B91C1C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止引入花哨的彩虹标签色，保持极致黑白灰反差
- 保持充足内边距（14px 至 16px）
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-booking`）与按钮圆角（`999px`）。