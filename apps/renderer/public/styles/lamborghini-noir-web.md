---
version: alpha
name: "Lamborghini 黑金超跑官网"
description: "黑暗中的舞台：纯黑大面积铺底，只用白和金点亮，标题全大写，所有元素都是锋利直角和六边形几何。"
colors:
  primary: "#FFC000"
  primaryText: "#000000"
  secondary: "#FFFFFF"
  background: "#000000"
  surface: "#181818"
  surfaceMuted: "#202020"
  sidebar: "#000000"
  text: "#FFFFFF"
  textSecondary: "#9E9E9E"
  border: "#2E2E2E"
  success: "#4ADE80"
  warning: "#FFC000"
  danger: "#F87171"
typography:
  h1:
    fontFamily: "'Helvetica Neue', Arial, 'PingFang SC', sans-serif"
    fontSize: "30px"
    fontWeight: "700"
    lineHeight: "1.25"
  h2:
    fontFamily: "'Helvetica Neue', Arial, 'PingFang SC', sans-serif"
    fontSize: "16px"
    fontWeight: "700"
    lineHeight: "1.4"
  body:
    fontFamily: "'Helvetica Neue', Arial, 'PingFang SC', sans-serif"
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.55"
  caption:
    fontFamily: "'Helvetica Neue', Arial, 'PingFang SC', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "0px"
  md: "0px"
  lg: "0px"
spacing:
  sm: "8px"
  md: "20px"
  lg: "56px"
components:
  page:
    layout: "dm-lamborghini"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "0px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.lamborghini.com)（MIT）
- **布局骨架**：黑金超跑官网（`layout: dm-lamborghini`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `0px`，卡片圆角 `0px`
- **整体气质**：像聚光灯下的机器。所有东西都从黑暗中浮现，金色只出现在最关键的地方。
- **版式要点**：居中极简顶栏 + 整屏黑色主视觉（六边形线框、速度线、超大全大写车名）+ 金色参数 + 直角按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#FFC000`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#000000`。次强调色 `#FFFFFF` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#000000`，侧栏底色 `#000000`，卡片表面 `#181818`，填充浅层 `#202020`，边框使用 `1px solid #2E2E2E`。
- **文字与语义色**：主文字 `#FFFFFF`，辅助文字 `#9E9E9E`，成功 `#4ADE80`、提醒 `#FFC000`、危险 `#F87171`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`'Helvetica Neue', Arial, 'PingFang SC', sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要任何圆角
- 金色只用于关键数据和主按钮
- 标题全大写并加宽字距
- 大面积保持纯黑，不要灰色背景块
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-lamborghini`）与按钮圆角（`0px`）。