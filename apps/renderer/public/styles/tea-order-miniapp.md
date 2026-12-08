---
version: alpha
name: "新茶饮咖啡点单小程序"
description: "面向现制茶饮、咖啡馆与烘焙轻食门店的自提外送点单小程序视觉规范。"
colors:
  primary: "#3B2314"
  primaryText: "#FFFFFF"
  secondary: "#4D7C0F"
  background: "#FAF8F5"
  surface: "#FFFFFF"
  surfaceMuted: "#F2EDE6"
  sidebar: "#F2EDE6"
  text: "#1F1611"
  textSecondary: "#6B5E55"
  border: "#E8E0D5"
  success: "#4D7C0F"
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
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "miniapp-order"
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

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：提炼自新消费茶饮点单规范（CC0 / 自有提炼）
- **布局骨架**：左右分栏点单流（`layout: miniapp-order`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `12px`
- **整体气质**：温润、有香气、点单高效。奶油白与烘焙深棕营造现萃质感，左侧分类栏固定，右侧饮品一目了然。
- **版式要点**：门店距离与自提/外送切换 + 左侧 88px 分类栏 + 右侧饮品卡与选规格 + 底部悬浮深棕取餐袋。

## 2. 色彩角色与层级规则

- **主色（Primary `#3B2314`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#4D7C0F` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FAF8F5`，侧栏底色 `#F2EDE6`，卡片表面 `#FFFFFF`，填充浅层 `#F2EDE6`，边框使用 `1px solid #E8E0D5`。
- **文字与语义色**：主文字 `#1F1611`，辅助文字 `#6B5E55`，成功 `#4D7C0F`、提醒 `#B45309`、危险 `#C43E3E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止用高饱和荧光色破坏原叶茶与烘焙咖啡的温润质感
- 底部结算条悬浮留边距，突出杯数与实付金额
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-order`）与按钮圆角（`999px`）。