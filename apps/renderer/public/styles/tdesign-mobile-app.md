---
version: alpha
name: "TDesign 移动客户端"
description: "腾讯 TDesign 移动端规范，面向金融记账与高清晰度数字场景的视觉系统。"
colors:
  primary: "#0052D9"
  primaryText: "#FFFFFF"
  secondary: "#029CD4"
  background: "#F3F3F3"
  surface: "#FFFFFF"
  surfaceMuted: "#F3F3F3"
  sidebar: "#FFFFFF"
  text: "#181818"
  textSecondary: "#5E5E5E"
  border: "#E0E0E0"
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
  sm: "4px"
  md: "6px"
  lg: "9px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "app-finance"
    headingStyle: "compact-ui"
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
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[TDesign Mobile](https://tdesign.tencent.com/mobile-vue/overview)（MIT）
- **布局骨架**：高对比数字账本（`layout: app-finance`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `6px`，卡片圆角 `9px`
- **整体气质**：严谨、利落、层级分明。强调首屏结余数字可读性与规整的 6px 业务圆角，支持隐私金额隐藏。
- **版式要点**：顶部标题与记一笔按钮 + 深蓝资产总览卡 + 分类筛选 + 分组收支账单 + 底部 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#0052D9`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#029CD4` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F3F3F3`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F3F3F3`，边框使用 `1px solid #E0E0E0`。
- **文字与语义色**：主文字 `#181818`，辅助文字 `#5E5E5E`，成功 `#2BA471`、提醒 `#E37318`、危险 `#D54941`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 避免小字号浅灰字导致户外弱可读性，次要文字对比度保持充足
- 所有金额严格开启 tabular-nums 右对齐
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-finance`）与按钮圆角（`6px`）。