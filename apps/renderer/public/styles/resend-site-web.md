---
version: alpha
name: "Resend 黑曜石 API 官网"
description: "参考 Resend 官网的极客开发产品规范：纯黑画布、银白渐变大字、翡翠绿实时状态与动态代码/日志投递卡片。"
colors:
  primary: "#10B981"
  primaryText: "#031A12"
  secondary: "#38BDF8"
  background: "#000000"
  surface: "#0E0E11"
  surfaceMuted: "#18181D"
  sidebar: "#09090B"
  text: "#FAFAFA"
  textSecondary: "#A1A1AA"
  border: "#26262C"
  success: "#10B981"
  warning: "#F59E0B"
  danger: "#EF4444"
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
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.6"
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
  lg: "28px"
components:
  page:
    layout: "site-resend"
    headingStyle: "tight-display"
    bgPattern: "dots"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 20px 50px rgba(0,0,0,0.6)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Resend Site](https://resend.com)（CC0 / 自有提炼）
- **布局骨架**：黑曜石极客官网（`layout: site-resend`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `18px`
- **整体气质**：冷峻精致、工艺感拉满。纯黑底色衬托金属银标题与翡翠绿实时脉冲，代码与数据状态一目了然。
- **版式要点**：极简顶栏 + 金属银渐变首屏 + 3 格动态开发卡片（实时事件流、API 代码响应卡、全球送达率波形卡）。

## 2. 色彩角色与层级规则

- **主色（Primary `#10B981`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#031A12`。次强调色 `#38BDF8` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#000000`，侧栏底色 `#09090B`，卡片表面 `#0E0E11`，填充浅层 `#18181D`，边框使用 `1px solid #26262C`。
- **文字与语义色**：主文字 `#FAFAFA`，辅助文字 `#A1A1AA`，成功 `#10B981`、提醒 `#F59E0B`、危险 `#EF4444`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 翡翠绿主按钮上必须使用深色文字 `#031A12` 以保证高对比度
- 代码片段统一使用等宽字体并保留干净行距
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-resend`）与按钮圆角（`999px`）。