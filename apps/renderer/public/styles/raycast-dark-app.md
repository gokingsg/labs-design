---
version: alpha
name: "Raycast 暗黑红效率启动器 APP"
description: "面向效率工具、AI 快捷指令与剪贴板管理的深色移动端视觉系统。"
colors:
  primary: "#E03E3E"
  primaryText: "#FFFFFF"
  secondary: "#F97316"
  background: "#0D0D10"
  surface: "#18181D"
  surfaceMuted: "#23232A"
  sidebar: "#0D0D10"
  text: "#F3F4F6"
  textSecondary: "#9CA3AF"
  border: "#2A2A33"
  success: "#22C55E"
  warning: "#F59E0B"
  danger: "#E03E3E"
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
  md: "10px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "app-raycast-dark"
    headingStyle: "display-bold"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "10px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Raycast 效率工具视觉](https://www.raycast.com)（CC0 / 自有提炼）
- **布局骨架**：暗黑红指令中心（`layout: app-raycast-dark`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `10px`，卡片圆角 `12px`
- **整体气质**：锋利、迅捷、极客质感。纯黑深空底面上只用鲜明珊瑚红点亮指令图标与执行反馈，右侧配等宽快捷键徽标。
- **版式要点**：顶部大搜索指令框 + 高密度命令列表（图标 + 标题说明 + 等宽徽标）+ 暗色底部 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#E03E3E`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#F97316` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#0D0D10`，侧栏底色 `#0D0D10`，卡片表面 `#18181D`，填充浅层 `#23232A`，边框使用 `1px solid #2A2A33`。
- **文字与语义色**：主文字 `#F3F4F6`，辅助文字 `#9CA3AF`，成功 `#22C55E`、提醒 `#F59E0B`、危险 `#E03E3E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 珊瑚红只用于核心图标、选中态与执行反馈，不要做成全屏大红背景
- 快捷键、短语和代码标识必须用等宽字体
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-raycast-dark`）与按钮圆角（`10px`）。