---
version: alpha
name: "SpaceX 任务黑幕官网"
description: "以任务为中心：纯黑底、整屏发射影像、全大写窄体标题和细描边按钮，数据像控制台一样排列。"
colors:
  primary: "#FFFFFF"
  primaryText: "#000000"
  secondary: "#F0F0FA"
  background: "#000000"
  surface: "#0A0A0A"
  surfaceMuted: "#141416"
  sidebar: "#000000"
  text: "#FFFFFF"
  textSecondary: "#A3A3AD"
  border: "#3A3A3F"
  success: "#4ADE80"
  warning: "#FBBF24"
  danger: "#F87171"
typography:
  h1:
    fontFamily: "'D-DIN', 'DIN Alternate', 'Arial Narrow', 'PingFang SC', sans-serif"
    fontSize: "30px"
    fontWeight: "700"
    lineHeight: "1.25"
  h2:
    fontFamily: "'D-DIN', 'DIN Alternate', 'Arial Narrow', 'PingFang SC', sans-serif"
    fontSize: "16px"
    fontWeight: "700"
    lineHeight: "1.4"
  body:
    fontFamily: "'D-DIN', 'DIN Alternate', 'Arial Narrow', 'PingFang SC', sans-serif"
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.5"
  caption:
    fontFamily: "'D-DIN', 'DIN Alternate', 'Arial Narrow', 'PingFang SC', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "0px"
  md: "4px"
  lg: "8px"
spacing:
  sm: "8px"
  md: "18px"
  lg: "48px"
components:
  page:
    layout: "dm-spacex"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "2px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.spacex.com)（MIT）
- **布局骨架**：任务黑幕官网（`layout: dm-spacex`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `2px`，卡片圆角 `8px`
- **整体气质**：冷静、宏大、像任务控制中心。纯黑里只有影像、全大写的白字和几组关键数据。
- **版式要点**：透明顶栏 + 整屏发射画面（左下全大写标题和描边按钮）+ 一排任务数据 + 下一次任务预告。

## 2. 色彩角色与层级规则

- **主色（Primary `#FFFFFF`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#000000`。次强调色 `#F0F0FA` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#000000`，侧栏底色 `#000000`，卡片表面 `#0A0A0A`，填充浅层 `#141416`，边框使用 `1px solid #3A3A3F`。
- **文字与语义色**：主文字 `#FFFFFF`，辅助文字 `#A3A3AD`，成功 `#4ADE80`、提醒 `#FBBF24`、危险 `#F87171`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`'D-DIN', 'DIN Alternate', 'Arial Narrow', 'PingFang SC', sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 标题全部大写、窄体、行距紧
- 按钮只用细描边，悬停时反白
- 不要圆润可爱的元素
- 除了白和灰不要别的颜色
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-spacex`）与按钮圆角（`2px`）。