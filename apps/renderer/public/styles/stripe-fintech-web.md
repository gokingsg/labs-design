---
version: alpha
name: "Stripe 科技金融控制台"
description: "参考 Stripe 计费与营收台设计的现代金融科技桌面界面规范，强调数字精确感与轻盈投影分层。"
colors:
  primary: "#635BFF"
  primaryText: "#FFFFFF"
  secondary: "#00B89C"
  background: "#F6F9FC"
  surface: "#FFFFFF"
  surfaceMuted: "#F1F5F9"
  sidebar: "#FFFFFF"
  text: "#0A2540"
  textSecondary: "#425466"
  border: "#E3E8EE"
  success: "#0E9F6E"
  warning: "#D97706"
  danger: "#DF1B41"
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
  sm: "4px"
  md: "8px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  page:
    layout: "web-fintech"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "8px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 4px 18px rgba(10,37,64,0.06)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Stripe 金融科技设计语言](https://stripe.com)（CC0 / 自有提炼）
- **布局骨架**：金融指标仪表台（`layout: web-fintech`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `8px`，卡片圆角 `12px`
- **整体气质**：精密、现代、可信赖。`#0A2540` 深海墨蓝正文配 `#F6F9FC` 冰白画布与 `#635BFF` 标志性靛紫，让数据报表干净通透。
- **版式要点**：白色轻侧栏 + 顶部微紫渐变过渡区 + 柔和投影 KPI 与趋势柱图 + 实时流水表。

## 2. 色彩角色与层级规则

- **主色（Primary `#635BFF`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#00B89C` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F6F9FC`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F1F5F9`，边框使用 `1px solid #E3E8EE`。
- **文字与语义色**：主文字 `#0A2540`，辅助文字 `#425466`，成功 `#0E9F6E`、提醒 `#D97706`、危险 `#DF1B41`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 金额和交易单号全部开启 tabular-nums 等宽对齐
- 正文避免使用纯黑 `#000000`，统一采用深海墨蓝 `#0A2540`
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`web-fintech`）与按钮圆角（`8px`）。