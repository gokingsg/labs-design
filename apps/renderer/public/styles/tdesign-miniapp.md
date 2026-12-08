---
version: alpha
name: "TDesign 微信小程序版"
description: "腾讯 TDesign 小程序组件规范，兼顾品牌专业度与触屏手势友好度。"
colors:
  primary: "#0052D9"
  primaryText: "#FFFFFF"
  secondary: "#2BA471"
  background: "#F6F6F6"
  surface: "#FFFFFF"
  surfaceMuted: "#F3F3F3"
  sidebar: "#FFFFFF"
  text: "#181818"
  textSecondary: "#5E5E5E"
  border: "#E7E7E7"
  success: "#2BA471"
  warning: "#E37318"
  danger: "#D54941"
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
    fontSize: "14px"
    fontWeight: "400"
    lineHeight: "1.55"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "9px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "miniapp-cards"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 2px 10px rgba(0,0,0,0.04)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：[TDesign MiniProgram](https://tdesign.tencent.com/miniprogram/overview)（MIT）
- **布局骨架**：小程序卡片流（`layout: miniapp-cards`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `12px`
- **整体气质**：清爽、可信赖、模块化。12px 外边距包裹圆角柔影白卡，主操作按钮采用全胶囊形态。
- **版式要点**：顶部微信胶囊导航 + 会员权益卡 + 胶囊分类筛选 + 活动卡片流 + 底部吸底胶囊按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#0052D9`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#2BA471` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F6F6F6`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F3F3F3`，边框使用 `1px solid #E7E7E7`。
- **文字与语义色**：主文字 `#181818`，辅助文字 `#5E5E5E`，成功 `#2BA471`、提醒 `#E37318`、危险 `#D54941`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 卡片左右外边距统一 12px，避免贴死屏幕边缘
- 避开右上角胶囊热区
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-cards`）与按钮圆角（`999px`）。