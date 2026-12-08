---
version: alpha
name: "Tesla 极简展厅官网"
description: "数字展厅：100vh 主视觉、居中标题和两颗按钮，蓝色只给主要行动，其余全是灰和白。"
colors:
  primary: "#3E6AE1"
  primaryText: "#FFFFFF"
  secondary: "#171A20"
  background: "#FFFFFF"
  surface: "#F4F4F4"
  surfaceMuted: "#EEEEEE"
  sidebar: "#F4F4F4"
  text: "#171A20"
  textSecondary: "#5C5E62"
  border: "#E2E2E2"
  success: "#12805C"
  warning: "#B35C00"
  danger: "#C8102E"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "20px"
    fontWeight: "500"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "500"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.5"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "4px"
  lg: "8px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "40px"
components:
  page:
    layout: "dm-tesla"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "4px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 8px 24px rgba(23,26,32,0.08)"
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.tesla.com)（MIT）
- **布局骨架**：极简展厅官网（`layout: dm-tesla`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `4px`，卡片圆角 `8px`
- **整体气质**：极端克制的数字展厅。整屏画面就是全部，文字和按钮只占很小的位置，情绪全部交给画面。
- **版式要点**：透明顶栏 + 100vh 主视觉（居中车型名、副标题、两颗 4px 圆角按钮）+ 下一屏重复同样结构。

## 2. 色彩角色与层级规则

- **主色（Primary `#3E6AE1`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#171A20` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#F4F4F4`，卡片表面 `#F4F4F4`，填充浅层 `#EEEEEE`，边框使用 `1px solid #E2E2E2`。
- **文字与语义色**：主文字 `#171A20`，辅助文字 `#5C5E62`，成功 `#12805C`、提醒 `#B35C00`、危险 `#C8102E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要多余的装饰和图标
- 主视觉上只放标题、一行副标题和两颗按钮
- 按钮圆角保持 4px，不要胶囊
- 不要彩色强调，除了主按钮的蓝
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-tesla`）与按钮圆角（`4px`）。