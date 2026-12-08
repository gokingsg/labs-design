---
version: alpha
name: "WeUI 微信原生小程序"
description: "微信官方 WeUI 设计语言，贴合小程序胶囊导航、单元格列表与主次按钮规范。"
colors:
  primary: "#07C160"
  primaryText: "#FFFFFF"
  secondary: "#10AEFF"
  background: "#EDEDED"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F7F7"
  sidebar: "#FFFFFF"
  text: "#191919"
  textSecondary: "#575757"
  border: "#E5E5E5"
  success: "#07C160"
  warning: "#FA9D3B"
  danger: "#FA5151"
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
    fontSize: "15px"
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
  lg: "10px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  page:
    layout: "miniapp-cells"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "8px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：[WeUI Official](https://weui.io)（MIT）
- **布局骨架**：微信分组单元格（`layout: miniapp-cells`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `8px`，卡片圆角 `10px`
- **整体气质**：克制、熟悉、即用即走。遵循微信用户肌肉记忆，15px 舒适触屏字号，右上角为胶囊按钮留出安全空间。
- **版式要点**：顶部居中标题栏预留右侧 87px 胶囊区，内容按分组白卡单元格纵向排布，底部固定微信绿主按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#07C160`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#10AEFF` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#EDEDED`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F7F7F7`，边框使用 `1px solid #E5E5E5`。
- **文字与语义色**：主文字 `#191919`，辅助文字 `#575757`，成功 `#07C160`、提醒 `#FA9D3B`、危险 `#FA5151`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 右上角导航栏区域严禁放置自定义图标按钮（会与微信胶囊重叠）
- 主操作只用 `#07C160` 实心绿按钮，不做花哨渐变
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-cells`）与按钮圆角（`8px`）。