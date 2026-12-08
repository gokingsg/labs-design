---
version: alpha
name: "Apple 影廊极简官网"
description: "以产品为主角的展厅式官网：明暗交替的整屏产品格、SF Pro 负字距大标题、只用一种行动蓝。"
colors:
  primary: "#0066CC"
  primaryText: "#FFFFFF"
  secondary: "#2997FF"
  background: "#FFFFFF"
  surface: "#F5F5F7"
  surfaceMuted: "#FAFAFC"
  sidebar: "#F5F5F7"
  text: "#1D1D1F"
  textSecondary: "#6E6E73"
  border: "#E0E0E0"
  success: "#1A7F37"
  warning: "#B25000"
  danger: "#D70015"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "30px"
    fontWeight: "600"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "16px"
    fontWeight: "600"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "17px"
    fontWeight: "400"
    lineHeight: "1.47"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "8px"
  md: "11px"
  lg: "18px"
spacing:
  sm: "8px"
  md: "20px"
  lg: "48px"
components:
  page:
    layout: "dm-apple"
    headingStyle: "tight-display"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "980px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 20px 40px rgba(0,0,0,0.12)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[getdesign.md · VoltAgent/awesome-design-md](https://www.apple.com)（MIT）
- **布局骨架**：影廊极简官网（`layout: dm-apple`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `980px`，卡片圆角 `18px`
- **整体气质**：像美术馆一样安静。大片留白和明暗交替的整屏格子托住产品，标题用负字距的 SF Pro，界面本身几乎不存在。
- **版式要点**：44px 毛玻璃顶栏 + 居中超大标题和两个文字链接 + 产品主视觉 + 明暗交替的两列产品格。

## 2. 色彩角色与层级规则

- **主色（Primary `#0066CC`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#2997FF` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#F5F5F7`，卡片表面 `#F5F5F7`，填充浅层 `#FAFAFC`，边框使用 `1px solid #E0E0E0`。
- **文字与语义色**：主文字 `#1D1D1F`，辅助文字 `#6E6E73`，成功 `#1A7F37`、提醒 `#B25000`、危险 `#D70015`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', 'PingFang SC', 'Hiragino Sans GB', sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `17px`，多行中文行高保持 `1.47`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要装饰性渐变和花哨阴影，阴影只用在产品图下方
- 行动色只用一种蓝，不要第二个强调色
- 不要卡片描边堆叠，靠留白和明暗分区
- 按钮和链接用胶囊或文字链接加箭头
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`dm-apple`）与按钮圆角（`980px`）。