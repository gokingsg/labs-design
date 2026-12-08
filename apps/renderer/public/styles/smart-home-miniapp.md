---
version: alpha
name: "极简智能家居小程序"
description: "面向智能硬件、全屋照明与环境控制的小程序视觉规范，强调单手开关反馈与状态直觉。"
colors:
  primary: "#0284C7"
  primaryText: "#FFFFFF"
  secondary: "#D97706"
  background: "#F2F4F7"
  surface: "#FFFFFF"
  surfaceMuted: "#E8EEF5"
  sidebar: "#FFFFFF"
  text: "#0F172A"
  textSecondary: "#64748B"
  border: "#E2E8F0"
  success: "#16A34A"
  warning: "#D97706"
  danger: "#DC2626"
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
  md: "10px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "miniapp-iot"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 2px 10px rgba(15,23,42,0.04)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：提炼自现代智能家居控制规范（CC0 / 自有提炼）
- **布局骨架**：智能家居磁贴网（`layout: miniapp-iot`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：冷静、顺手、状态一眼可辨。关闭设备保持纯白安静，开启后磁贴微染青蓝并点亮开关滑块。
- **版式要点**：温湿度环境摘要卡 + 三格一键场景模式 + 双列设备磁贴开关网 + 底部全关控制条。

## 2. 色彩角色与层级规则

- **主色（Primary `#0284C7`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#D97706` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F2F4F7`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#E8EEF5`，边框使用 `1px solid #E2E8F0`。
- **文字与语义色**：主文字 `#0F172A`，辅助文字 `#64748B`，成功 `#16A34A`、提醒 `#D97706`、危险 `#DC2626`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 设备开关热区要覆盖整张磁贴，不只限于右上角小滑块
- 开启与关闭状态必须同时靠底色、描边和滑块位置区分
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-iot`）与按钮圆角（`999px`）。