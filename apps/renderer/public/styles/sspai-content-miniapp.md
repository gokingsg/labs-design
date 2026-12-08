---
version: alpha
name: "杂志感内容社区小程序"
description: "面向数字生活、专栏阅读与兴趣社区的小程序视觉规范，强调中文长文易读性与封面节奏。"
colors:
  primary: "#D7191A"
  primaryText: "#FFFFFF"
  secondary: "#4B5563"
  background: "#F8F8F7"
  surface: "#FFFFFF"
  surfaceMuted: "#F1F1EF"
  sidebar: "#FFFFFF"
  text: "#1A1A1A"
  textSecondary: "#666666"
  border: "#E6E6E3"
  success: "#15803D"
  warning: "#D97706"
  danger: "#D7191A"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "700"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "700"
    lineHeight: "1.4"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: "400"
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "8px"
  lg: "12px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "miniapp-editorial"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：[参考少数派中文阅读排版](https://sspai.com)（CC0 / 自有提炼）
- **布局骨架**：杂志图文社区流（`layout: miniapp-editorial`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `12px`
- **整体气质**：干净、耐读、杂志编辑感。大面积暖白纸面托起深色主编精选头图与克制猩红焦点，让文字本身成为主角。
- **版式要点**：顶部微信胶囊 + 下划线分类导航 + 深色编辑精选封面卡 + 图文摘要流与收藏交互。

## 2. 色彩角色与层级规则

- **主色（Primary `#D7191A`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#4B5563` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F8F8F7`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F1F1EF`，边框使用 `1px solid #E6E6E3`。
- **文字与语义色**：主文字 `#1A1A1A`，辅助文字 `#666666`，成功 `#15803D`、提醒 `#D97706`、危险 `#D7191A`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 红色品牌色仅用于主编角标、选中下划线与收藏高亮，严禁大面积铺红
- 文章摘要严格保持 1.55 以上行高
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-editorial`）与按钮圆角（`999px`）。