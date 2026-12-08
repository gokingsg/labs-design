---
version: alpha
name: "暗黑高燃运动健身 APP"
description: "面向跑步、健身课表与体能数据追踪的高对比度暗黑移动视觉规范。"
colors:
  primary: "#A3E635"
  primaryText: "#0A0E05"
  secondary: "#FB923C"
  background: "#0E1116"
  surface: "#171C24"
  surfaceMuted: "#222936"
  sidebar: "#0E1116"
  text: "#F4F7F5"
  textSecondary: "#94A3B8"
  border: "#263040"
  success: "#A3E635"
  warning: "#FB923C"
  danger: "#F87171"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "800"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "800"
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
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-fitness-dark"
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
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：提炼自现代暗黑运动健身应用（CC0 / 自有提炼）
- **布局骨架**：高燃运动数据台（`layout: app-fitness-dark`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：充满能量、户外暗光下极易读。深炭底衬托超大粗体荧光青柠跑量数字与活力橙心率指标，动作干脆。
- **版式要点**：顶部目标与连续天数 + 粗体核心跑量与开始训练胶囊钮 + 3 格配速心率数据 + 训练课表 + 暗色 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#A3E635`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#0A0E05`。次强调色 `#FB923C` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#0E1116`，侧栏底色 `#0E1116`，卡片表面 `#171C24`，填充浅层 `#222936`，边框使用 `1px solid #263040`。
- **文字与语义色**：主文字 `#F4F7F5`，辅助文字 `#94A3B8`，成功 `#A3E635`、提醒 `#FB923C`、危险 `#F87171`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 荧光青柠绿主按钮上必须使用深黑文字 `#0A0E05`，严禁放白字
- 所有距离、配速、心率数字统一启用 tabular-nums
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-fitness-dark`）与按钮圆角（`999px`）。