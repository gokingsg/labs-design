---
version: alpha
name: "AI 问答探索 APP"
description: "面向 AI 搜索、智能助手与知识问答类移动应用的视觉体系，强调答案可读性与可追溯来源。"
colors:
  primary: "#20808D"
  primaryText: "#FFFFFF"
  secondary: "#2E7D4F"
  background: "#FCFCF9"
  surface: "#FFFFFF"
  surfaceMuted: "#F3F3EE"
  sidebar: "#FCFCF9"
  text: "#13343B"
  textSecondary: "#5A6B6E"
  border: "#E5E5DF"
  success: "#2E7D4F"
  warning: "#B45309"
  danger: "#C43E3E"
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
    lineHeight: "1.65"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "10px"
  lg: "14px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-ai"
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

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Perplexity 与 The Shape of AI](https://www.perplexity.ai)（CC0 / 自有提炼）
- **布局骨架**：AI 问答探索流（`layout: app-ai`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `14px`
- **整体气质**：冷静、可信、零视觉噪音。暖白画布配深青绿引用编号与可点来源卡，底部悬浮胶囊输入框随时追问。
- **版式要点**：问题大标题 + 双列来源引用卡 + 结构化正文与编号角标 + 追问建议 + 悬浮 AI 输入条与 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#20808D`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#2E7D4F` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FCFCF9`，侧栏底色 `#FCFCF9`，卡片表面 `#FFFFFF`，填充浅层 `#F3F3EE`，边框使用 `1px solid #E5E5DF`。
- **文字与语义色**：主文字 `#13343B`，辅助文字 `#5A6B6E`，成功 `#2E7D4F`、提醒 `#B45309`、危险 `#C43E3E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.65`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止使用霓虹紫粉 AI 渐变背景，保持阅读优先的极简纸面质感
- 回答内容必须配套可追溯的来源卡片与追问建议
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-ai`）与按钮圆角（`999px`）。