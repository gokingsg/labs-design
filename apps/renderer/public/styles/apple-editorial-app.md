---
version: alpha
name: "极简留白画册 APP"
description: "参考 Apple Today 与健康应用的极简留白移动设计语言，强调视觉节奏、清晰字阶与克制交互。"
colors:
  primary: "#0071E3"
  primaryText: "#FFFFFF"
  secondary: "#34C759"
  background: "#F5F5F7"
  surface: "#FFFFFF"
  surfaceMuted: "#EBEBF0"
  sidebar: "#FFFFFF"
  text: "#1D1D1F"
  textSecondary: "#6E6E73"
  border: "#E5E5EA"
  success: "#248A3D"
  warning: "#B25000"
  danger: "#D70015"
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
  lg: "18px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "20px"
components:
  page:
    layout: "app-editorial"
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
    shadow: "0 6px 20px rgba(0,0,0,0.06)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Apple 中国与 iOS 原生规范](https://www.apple.com.cn)（CC0 / 自有提炼）
- **布局骨架**：大留白画册发现（`layout: app-editorial`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `18px`
- **整体气质**：克制、高级、呼吸感。用 `#F5F5F7` 浅灰底衬托纯白大圆角卡片与深色专题大卡，仅用系统蓝点亮焦点操作。
- **版式要点**：大字号「今日」标题 + 全出血专题大卡 + 今日节律打卡列表 + 毛玻璃底部 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#0071E3`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#34C759` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F5F5F7`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#EBEBF0`，边框使用 `1px solid #E5E5EA`。
- **文字与语义色**：主文字 `#1D1D1F`，辅助文字 `#6E6E73`，成功 `#248A3D`、提醒 `#B25000`、危险 `#D70015`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 避免密密麻麻的小标签堆砌，每张卡片只突出一个主标题和一条核心操作
- 卡片靠柔和阴影和底色反差分层，少用粗边框
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-editorial`）与按钮圆角（`999px`）。