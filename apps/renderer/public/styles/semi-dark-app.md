---
version: alpha
name: "Semi 暗夜流光 APP"
description: "参考抖音前端 Semi Design 暗色规范调校的沉浸式深色移动应用系统。"
colors:
  primary: "#3B82F6"
  primaryText: "#FFFFFF"
  secondary: "#22D3EE"
  background: "#111217"
  surface: "#1B1D26"
  surfaceMuted: "#242734"
  sidebar: "#111217"
  text: "#F4F5F8"
  textSecondary: "#9CA3AF"
  border: "#2B2F3E"
  success: "#10B981"
  warning: "#F59E0B"
  danger: "#EF4444"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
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
  md: "12px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "app-media-dark"
    headingStyle: "display-bold"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 8px 24px rgba(0,0,0,0.4)"
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[Semi Design System](https://semi.design)（MIT）
- **布局骨架**：暗夜沉浸影音台（`layout: app-media-dark`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：沉浸、现代、高对比夜间可读性。`#111217` 底色上浮起 `#1B1D26` 圆角卡片，底部悬浮迷你播放器。
- **版式要点**：OLED 深色分层 + 续播进度卡 + 节目列表 + 悬浮胶囊播放条 + 暗色底部 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#3B82F6`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#22D3EE` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#111217`，侧栏底色 `#111217`，卡片表面 `#1B1D26`，填充浅层 `#242734`，边框使用 `1px solid #2B2F3E`。
- **文字与语义色**：主文字 `#F4F5F8`，辅助文字 `#9CA3AF`，成功 `#10B981`、提醒 `#F59E0B`、危险 `#EF4444`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 深色界面禁止使用纯白 `#FFFFFF` 大色块刺眼背景
- 不要堆砌霓虹紫粉渐变，保持干净的电光蓝与青色点缀
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-media-dark`）与按钮圆角（`999px`）。