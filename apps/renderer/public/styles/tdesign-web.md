---
version: alpha
name: "TDesign 腾讯桌面端"
description: "基于腾讯 TDesign 桌面端 Token 规范，强调包容、稳重与严谨对齐。"
colors:
  primary: "#0052D9"
  primaryText: "#FFFFFF"
  secondary: "#029CD4"
  background: "#EEEEEE"
  surface: "#FFFFFF"
  surfaceMuted: "#F3F3F3"
  sidebar: "#FFFFFF"
  text: "#181818"
  textSecondary: "#5E5E5E"
  border: "#DCDCDC"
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
    lineHeight: "1.57"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "2px"
  md: "3px"
  lg: "4px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  page:
    layout: "sidebar-light"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "3px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[TDesign Desktop](https://tdesign.tencent.com)（MIT）
- **布局骨架**：标准侧栏中台（`layout: sidebar-light`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `3px`，卡片圆角 `4px`
- **整体气质**：沉稳、规整、近直角工具感。3px 微圆角与高对比 `#0052D9` 腾讯蓝形成鲜明的严肃业务气质。
- **版式要点**：顶部品牌强调边线 + 极简 1px 描边白卡 + 3px 直角控件与表头。

## 2. 色彩角色与层级规则

- **主色（Primary `#0052D9`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#029CD4` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#EEEEEE`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F3F3F3`，边框使用 `1px solid #DCDCDC`。
- **文字与语义色**：主文字 `#181818`，辅助文字 `#5E5E5E`，成功 `#2BA471`、提醒 `#E37318`、危险 `#D54941`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.57`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 控件圆角严格保持 3px 至 4px，不要做成胶囊圆按钮
- 主色固定使用深邃的 `#0052D9`，不要替换成轻飘天蓝
- 所有图标统一 1.5px 线性 SVG
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`sidebar-light`）与按钮圆角（`3px`）。