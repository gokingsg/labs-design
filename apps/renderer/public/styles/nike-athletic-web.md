---
version: alpha
name: "Nike 运动大字报官网"
description: "运动品牌电商：黑白主调、巨型全大写报头、滚动标语条、胶囊按钮和大圆角商品卡，红色只用于折扣。"
colors:
  primary: "#111111"
  primaryText: "#FFFFFF"
  secondary: "#D30005"
  background: "#FFFFFF"
  surface: "#F5F5F5"
  surfaceMuted: "#EBEBEB"
  sidebar: "#FFFFFF"
  text: "#111111"
  textSecondary: "#6B6B6D"
  border: "#E5E5E5"
  success: "#007D48"
  warning: "#B45309"
  danger: "#D30005"
typography:
  h1:
    fontFamily: "'Helvetica Neue', Helvetica, Arial, 'PingFang SC', sans-serif"
    fontSize: "30px"
    fontWeight: "800"
    lineHeight: "1.25"
  h2:
    fontFamily: "'Helvetica Neue', Helvetica, Arial, 'PingFang SC', sans-serif"
    fontSize: "16px"
    fontWeight: "800"
    lineHeight: "1.4"
  body:
    fontFamily: "'Helvetica Neue', Helvetica, Arial, 'PingFang SC', sans-serif"
    fontSize: "16px"
    fontWeight: "400"
    lineHeight: "1.5"
  caption:
    fontFamily: "'Helvetica Neue', Helvetica, Arial, 'PingFang SC', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "18px"
  md: "24px"
  lg: "30px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "40px"
components:
  page:
    layout: "dm-nike"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "9999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.nike.com)（MIT）
- **布局骨架**：运动大字报官网（`layout: dm-nike`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `9999px`，卡片圆角 `30px`
- **整体气质**：有力、直接、充满动感。巨大的全大写标题像海报一样压住画面，商品图在浅灰卡片里排得整整齐齐。
- **版式要点**：顶部促销条 + 导航 + 滚动标语 + 巨型报头和主视觉 + 两颗胶囊按钮 + 四列商品卡。

## 2. 色彩角色与层级规则

- **主色（Primary `#111111`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#D30005` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#F5F5F5`，填充浅层 `#EBEBEB`，边框使用 `1px solid #E5E5E5`。
- **文字与语义色**：主文字 `#111111`，辅助文字 `#6B6B6D`，成功 `#007D48`、提醒 `#B45309`、危险 `#D30005`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`'Helvetica Neue', Helvetica, Arial, 'PingFang SC', sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `16px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 报头全大写、窄体、超粗，字距收紧
- 红色只用于折扣和售罄
- 按钮一律胶囊形
- 商品卡用浅灰底，不加描边和阴影
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-nike`）与按钮圆角（`9999px`）。