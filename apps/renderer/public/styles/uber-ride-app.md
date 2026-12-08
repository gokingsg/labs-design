---
version: alpha
name: "Uber 极简出行叫车 APP"
description: "参考 Uber iOS 的高效率出行设计规范：清爽矢量路线底图 + 白色圆角底部抽屉 + 纯黑醒目确认按钮。"
colors:
  primary: "#000000"
  primaryText: "#FFFFFF"
  secondary: "#276EF1"
  background: "#F3F3F3"
  surface: "#FFFFFF"
  surfaceMuted: "#EEEEEE"
  sidebar: "#FFFFFF"
  text: "#000000"
  textSecondary: "#545454"
  border: "#E2E2E2"
  success: "#05944F"
  warning: "#FFC043"
  danger: "#E11900"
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
    lineHeight: "1.45"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "12px"
  lg: "20px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-uber"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "10px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 -6px 24px rgba(0,0,0,0.08)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Uber iOS](https://www.uber.com)（CC0 / 自有提炼）
- **布局骨架**：地图抽屉叫车流（`layout: app-uber`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `10px`，卡片圆角 `20px`
- **整体气质**：果断、零废话、户外单手易操作。纯黑主钮和清晰 2px 选中框让用户在 3 秒内选定车型并下单。
- **版式要点**：上半屏简洁起终点路线预览图 + 下半屏白色圆角抽屉（3 档车型卡片带实时到达时间与价格）+ 底部全宽纯黑确认按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#000000`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#276EF1` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F3F3F3`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#EEEEEE`，边框使用 `1px solid #E2E2E2`。
- **文字与语义色**：主文字 `#000000`，辅助文字 `#545454`，成功 `#05944F`、提醒 `#FFC043`、危险 `#E11900`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.45`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 确认叫车按钮必须固定在底部全宽，单手拇指可直接触达
- 车型选中态用 2px 纯黑描边明确区隔，不依赖模糊浅影
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-uber`）与按钮圆角（`10px`）。