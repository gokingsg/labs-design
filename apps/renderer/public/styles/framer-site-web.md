---
version: alpha
name: "Framer 炫彩动效官网"
description: "参考 Framer 官网的创意动效展示规范：深墨黑画布、高饱和电光蓝紫渐变与带弹簧微动效的交互式布局卡片。"
colors:
  primary: "#0066EE"
  primaryText: "#FFFFFF"
  secondary: "#A855F7"
  background: "#050508"
  surface: "#101016"
  surfaceMuted: "#191924"
  sidebar: "#0A0A10"
  text: "#FFFFFF"
  textSecondary: "#A0A0B4"
  border: "#242436"
  success: "#10B981"
  warning: "#F59E0B"
  danger: "#F43F5E"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "800"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "800"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "8px"
  md: "14px"
  lg: "20px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "28px"
components:
  page:
    layout: "site-framer"
    headingStyle: "tight-display"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 24px 64px rgba(0,102,238,0.18)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Framer Site](https://www.framer.com)（CC0 / 自有提炼）
- **布局骨架**：炫彩动效官网（`layout: site-framer`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `20px`
- **整体气质**：大胆鲜活、富有创意表现力。大号渐变标题搭配实时律动的响应式画布卡片与物理弹簧曲线，极具视觉冲击。
- **版式要点**：居中渐变大标题 + 胶囊主按钮 + 3 列创意动效卡片（响应式断点自动伸缩卡、弹簧曲线预览卡、组件悬浮层叠卡）。

## 2. 色彩角色与层级规则

- **主色（Primary `#0066EE`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#A855F7` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#050508`，侧栏底色 `#0A0A10`，卡片表面 `#101016`，填充浅层 `#191924`，边框使用 `1px solid #242436`。
- **文字与语义色**：主文字 `#FFFFFF`，辅助文字 `#A0A0B4`，成功 `#10B981`、提醒 `#F59E0B`、危险 `#F43F5E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 背景保持纯墨黑以突出电光蓝紫渐变与卡片内部动效，避免灰蒙蒙的中间色铺底
- 标题字距适度收紧，保证大号中文标题紧凑有力
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-framer`）与按钮圆角（`999px`）。