---
version: alpha
name: "Strava 户外运动轨迹 APP"
description: "参考 Strava iOS 的户外运动记录与社区设计规范：火焰橙强调色、三列等宽运动指标与矢量路线轨迹卡片。"
colors:
  primary: "#FC4C02"
  primaryText: "#FFFFFF"
  secondary: "#1D4ED8"
  background: "#F7F7FA"
  surface: "#FFFFFF"
  surfaceMuted: "#EFEFF4"
  sidebar: "#FFFFFF"
  text: "#18181B"
  textSecondary: "#6B7280"
  border: "#E5E7EB"
  success: "#16A34A"
  warning: "#FC4C02"
  danger: "#DC2626"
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
    lineHeight: "1.5"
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
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-strava"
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
    shadow: "0 1px 4px rgba(0,0,0,0.04)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Strava iOS](https://www.strava.com)（CC0 / 自有提炼）
- **布局骨架**：运动轨迹数据流（`layout: app-strava`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：干练专业、数据驱动。白底衬托醒目火焰橙跑步轨迹线和清晰三列里程/配速/时长指标，鼓励社区互动点赞。
- **版式要点**：顶部本周跑量进度条 + 运动动态卡片（用户/标题/三列核心数据/矢量轨迹路线图/点赞互动）+ 底部带橙色「记录」TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#FC4C02`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#1D4ED8` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F7F7FA`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#EFEFF4`，边框使用 `1px solid #E5E7EB`。
- **文字与语义色**：主文字 `#18181B`，辅助文字 `#6B7280`，成功 `#16A34A`、提醒 `#FC4C02`、危险 `#DC2626`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 距离、配速、海拔三列指标严格左对齐并启用 tabular-nums
- 火焰橙轨迹线与主按钮形成视觉呼应，页面其余元素保持中性黑白灰
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-strava`）与按钮圆角（`999px`）。