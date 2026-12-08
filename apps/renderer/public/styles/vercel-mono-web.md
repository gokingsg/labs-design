---
version: alpha
name: "Vercel 黑白几何开发台"
description: "极致黑白灰几何秩序的现代开发者控制台规范，依靠 1px 边框、字重和等宽代码建立专业质感。"
colors:
  primary: "#000000"
  primaryText: "#FFFFFF"
  secondary: "#0070F3"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#FAFAFA"
  sidebar: "#FFFFFF"
  text: "#111111"
  textSecondary: "#666666"
  border: "#EAEAEA"
  success: "#16A34A"
  warning: "#D97706"
  danger: "#E00000"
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
  md: "6px"
  lg: "10px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  page:
    layout: "web-mono-grid"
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
- **设计来源**：[参考 Vercel 与 shadcn/ui](https://vercel.com)（CC0 / 自有提炼）
- **布局骨架**：黑白几何部署网（`layout: web-mono-grid`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `6px`，卡片圆角 `10px`
- **整体气质**：锋利、理性、零多余色彩。全站几乎只用黑白灰，用 `#EAEAEA` 1px 描边与悬停变黑反馈体现工程精度。
- **版式要点**：顶栏面包屑导航 + 搜索与环境分段开关 + 双列项目卡片网格 + 等宽 Git 提交条。

## 2. 色彩角色与层级规则

- **主色（Primary `#000000`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#0070F3` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#FAFAFA`，边框使用 `1px solid #EAEAEA`。
- **文字与语义色**：主文字 `#111111`，辅助文字 `#666666`，成功 `#16A34A`、提醒 `#D97706`、危险 `#E00000`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 卡片禁止使用重阴影或渐变背景，层级只靠 1px 边框与留白拉开
- 状态绿点只在 Ready / Online 等实时状态上小面积出现
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`web-mono-grid`）与按钮圆角（`6px`）。