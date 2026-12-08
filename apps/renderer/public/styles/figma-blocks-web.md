---
version: alpha
name: "Figma 撞色积木官网"
description: "黑白编辑框架被大块粉彩色块打断：青柠、淡紫、奶油、粉色区块，配多人协作光标和胶囊按钮。"
colors:
  primary: "#000000"
  primaryText: "#FFFFFF"
  secondary: "#C5B0F4"
  background: "#FFFFFF"
  surface: "#F7F7F5"
  surfaceMuted: "#F1F1F1"
  sidebar: "#FFFFFF"
  text: "#000000"
  textSecondary: "#5E5E5E"
  border: "#E6E6E6"
  success: "#15803D"
  warning: "#B45309"
  danger: "#B91C1C"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "30px"
    fontWeight: "700"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "700"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "400"
    lineHeight: "1.5"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "8px"
  md: "24px"
  lg: "32px"
spacing:
  sm: "8px"
  md: "20px"
  lg: "48px"
components:
  page:
    layout: "dm-figma"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "50px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.figma.com)（MIT）
- **布局骨架**：撞色积木官网（`layout: dm-figma`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `50px`，卡片圆角 `32px`
- **整体气质**：自信又好玩。页面主体是干净的黑白，每到一个故事段落就掉进一块饱和的粉彩色块，光标在上面走来走去。
- **版式要点**：黑白顶栏 + 超大黑色标题 + 胶囊按钮 + 粉彩色块拼贴（青柠、淡紫、奶油、粉）+ 移动的协作光标。

## 2. 色彩角色与层级规则

- **主色（Primary `#000000`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#C5B0F4` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#F7F7F5`，填充浅层 `#F1F1F1`，边框使用 `1px solid #E6E6E6`。
- **文字与语义色**：主文字 `#000000`，辅助文字 `#5E5E5E`，成功 `#15803D`、提醒 `#B45309`、危险 `#B91C1C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `16px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 框架严格黑白，颜色只出现在大色块里
- 按钮一律黑色胶囊
- 色块用大圆角，不加阴影
- 不要渐变，色块是纯色
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-figma`）与按钮圆角（`50px`）。