---
version: alpha
name: "ChatGPT 极简对话助手 APP"
description: "参考 ChatGPT iOS 的极简对话界面规范：纯白背景、用户浅灰气泡、AI 无框流式回答与底部圆润输入胶囊。"
colors:
  primary: "#171717"
  primaryText: "#FFFFFF"
  secondary: "#10A37F"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F4F4F4"
  sidebar: "#FFFFFF"
  text: "#0D0D0D"
  textSecondary: "#6E6E80"
  border: "#EAEAEA"
  success: "#10A37F"
  warning: "#D97706"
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
    fontSize: "14.5px"
    fontWeight: "400"
    lineHeight: "1.65"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "10px"
  md: "16px"
  lg: "22px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "20px"
components:
  page:
    layout: "app-chatgpt"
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
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · ChatGPT iOS](https://chatgpt.com)（CC0 / 自有提炼）
- **布局骨架**：极简对话助手流（`layout: app-chatgpt`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `22px`
- **整体气质**：克制安静、文字本身是唯一主角。AI 回复不加多余卡片边框，用户消息用柔和浅灰圆气泡自然区分。
- **版式要点**：顶部极简模型选择器与新对话图标 + 对话消息流 + 快捷提问胶囊（点击即发送）+ 底部圆润多模态语音输入栏。

## 2. 色彩角色与层级规则

- **主色（Primary `#171717`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#10A37F` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F4F4F4`，边框使用 `1px solid #EAEAEA`。
- **文字与语义色**：主文字 `#0D0D0D`，辅助文字 `#6E6E80`，成功 `#10A37F`、提醒 `#D97706`、危险 `#EF4444`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14.5px`，多行中文行高保持 `1.65`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- AI 回答正文不套厚重气泡框，依靠留白和舒适行高（1.65）建立阅读节奏
- 底部输入框始终保持单行圆胶囊质感，语音与发送按钮收在最右侧
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-chatgpt`）与按钮圆角（`999px`）。