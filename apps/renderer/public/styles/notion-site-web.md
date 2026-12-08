---
version: alpha
name: "Notion 暖白协作官网"
description: "参考 Notion 官网的轻盈模块化展示规范：纯净白纸、暖灰区块、清晰蓝主按钮与可切换的文档/看板/AI 动态积木卡片。"
colors:
  primary: "#0F6CBD"
  primaryText: "#FFFFFF"
  secondary: "#D95D39"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F6F3"
  sidebar: "#F7F6F3"
  text: "#191919"
  textSecondary: "#5C5B57"
  border: "#E6E4DF"
  success: "#1A7F5A"
  warning: "#C67D1A"
  danger: "#C93B2B"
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
    fontSize: "15.5px"
    fontWeight: "400"
    lineHeight: "1.65"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "12px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "28px"
components:
  page:
    layout: "site-notion"
    headingStyle: "tight-display"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "8px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 10px 30px -12px rgba(25,25,25,0.08)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Notion Site](https://www.notion.so)（CC0 / 自有提炼）
- **布局骨架**：暖白积木官网（`layout: site-notion`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `8px`，卡片圆角 `16px`
- **整体气质**：亲切友好、清晰易读。白底暖灰积木搭配柔和彩色标签和实时打字/拖拽动效，让复杂协作工具显得轻松易上手。
- **版式要点**：简洁白顶栏 + 居中大字与主按钮 + 暖灰底色 3 格动态积木卡片（AI 续写流、多视图切换卡、实时协作光标卡）。

## 2. 色彩角色与层级规则

- **主色（Primary `#0F6CBD`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#D95D39` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#F7F6F3`，卡片表面 `#FFFFFF`，填充浅层 `#F7F6F3`，边框使用 `1px solid #E6E4DF`。
- **文字与语义色**：主文字 `#191919`，辅助文字 `#5C5B57`，成功 `#1A7F5A`、提醒 `#C67D1A`、危险 `#C93B2B`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15.5px`，多行中文行高保持 `1.65`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 避免深色赛博霓虹或厚重渐变背景，保持白纸与暖灰 `#F7F6F3` 的轻盈对比
- 区块间距保持充裕留白，信息层次清晰
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-notion`）与按钮圆角（`8px`）。