---
version: alpha
name: "Stripe 流动极光官网"
description: "参考 Stripe 官网的浅色极光渐变展示规范：顶部流动彩色渐变幕布、锐利深蓝排版与下方动态支付/增长卡片组。"
colors:
  primary: "#5449F5"
  primaryText: "#FFFFFF"
  secondary: "#00B4D8"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F6F9FC"
  sidebar: "#F6F9FC"
  text: "#0A2540"
  textSecondary: "#425466"
  border: "#E3E8EE"
  success: "#00A66C"
  warning: "#D97706"
  danger: "#DF1B41"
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
    fontSize: "15.5px"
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
    layout: "site-stripe"
    headingStyle: "tight-display"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 18px 40px -16px rgba(10,37,64,0.14)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Stripe Site](https://stripe.com)（CC0 / 自有提炼）
- **布局骨架**：流动极光官网（`layout: site-stripe`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `18px`
- **整体气质**：明亮专业且充满动感。深海蓝主文字在纯白画布上极具权威感，斜切流动极光与轻盈悬浮的交互卡片形成视觉焦点。
- **版式要点**：流动极光顶区 + 左侧大号标题与胶囊按钮 + 下方 3 格动态业务卡片（实时成交曲线、全球结汇卡片、API 响应脉冲）。

## 2. 色彩角色与层级规则

- **主色（Primary `#5449F5`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#00B4D8` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#F6F9FC`，卡片表面 `#FFFFFF`，填充浅层 `#F6F9FC`，边框使用 `1px solid #E3E8EE`。
- **文字与语义色**：主文字 `#0A2540`，辅助文字 `#425466`，成功 `#00A66C`、提醒 `#D97706`、危险 `#DF1B41`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15.5px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 彩色渐变只用在顶部氛围幕布与关键高亮处，正文与卡片底色保持纯净白或冷灰 `#F6F9FC`
- 金额与增长百分比全部使用等宽数字 tabular-nums
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-stripe`）与按钮圆角（`999px`）。