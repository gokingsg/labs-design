---
version: alpha
name: "极简暗色研发工作台"
description: "深炭灰分层表面、半透明白描边与高精准单行排版的现代效率工具风格。"
colors:
  primary: "#5E6AD2"
  primaryText: "#FFFFFF"
  secondary: "#26B5CE"
  background: "#0B0C0E"
  surface: "#141519"
  surfaceMuted: "#1C1E26"
  sidebar: "#0F1014"
  text: "#F2F3F7"
  textSecondary: "#8A8F98"
  border: "#23252E"
  success: "#27A644"
  warning: "#F2994A"
  danger: "#EB5757"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "600"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "600"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: "400"
    lineHeight: "1.55"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "6px"
  lg: "8px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "22px"
components:
  page:
    layout: "minimal-dark"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "6px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[提炼自现代暗色效率工具（参考 awesome-design-md）](https://github.com/VoltAgent/awesome-design-md)（MIT）
- **布局骨架**：极简暗色工具流（`layout: minimal-dark`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `6px`，卡片圆角 `8px`
- **整体气质**：冷静、精密、零冗余装饰。全屏 90% 为深灰阶，列表采用 40px 紧凑单行工单流，仅在主操作与聚焦态点亮靛紫色。
- **版式要点**：极窄暗色侧栏 + 紧字距标题 + 1px 分割线紧凑单行列表，所有编号等宽显示。

## 2. 色彩角色与层级规则

- **主色（Primary `#5E6AD2`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#26B5CE` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#0B0C0E`，侧栏底色 `#0F1014`，卡片表面 `#141519`，填充浅层 `#1C1E26`，边框使用 `1px solid #23252E`。
- **文字与语义色**：主文字 `#F2F3F7`，辅助文字 `#8A8F98`，成功 `#27A644`、提醒 `#F2994A`、危险 `#EB5757`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `13px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要在大面积背景铺满紫色渐变，主色只用于主按钮与选中态
- 深色背景下靠表面明度差与 1px 细描边分层，不用重投影
- 严禁使用 emoji 装饰
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`minimal-dark`）与按钮圆角（`6px`）。