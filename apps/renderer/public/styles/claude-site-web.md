---
version: alpha
name: "Claude 暖陶纸感官网"
description: "参考 Anthropic / Claude 官网的人文 AI 展示规范：暖米纸底、衬线大标题、陶土红强调与柔和流畅的 AI 生成动态卡片。"
colors:
  primary: "#B84B2A"
  primaryText: "#FFFFFF"
  secondary: "#2F6F5B"
  background: "#FAF8F4"
  surface: "#FFFFFF"
  surfaceMuted: "#F2EEE6"
  sidebar: "#F4F0E8"
  text: "#1C1917"
  textSecondary: "#57534E"
  border: "#E5DFD5"
  success: "#2F6F5B"
  warning: "#B45309"
  danger: "#B91C1C"
typography:
  h1:
    fontFamily: "Georgia, 'Songti SC', 'STSong', 'Noto Serif SC', serif"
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
    fontSize: "15.5px"
    fontWeight: "400"
    lineHeight: "1.7"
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
    layout: "site-claude"
    headingStyle: "editorial-serif"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "10px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 12px 32px -14px rgba(28,25,23,0.08)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Anthropic Claude](https://claude.ai)（CC0 / 自有提炼）
- **布局骨架**：暖陶纸感官网（`layout: site-claude`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `10px`，卡片圆角 `20px`
- **整体气质**：温润、理性、充满人文质感。米白纸感画布与精致衬线标题消解技术冰冷感，流式生成动效柔和自然。
- **版式要点**：通透暖纸顶栏 + 衬线大标题与陶土红主钮 + 3 格动态研究卡片（流式思考生成卡、长文结构提炼卡、代码协作预览卡）。

## 2. 色彩角色与层级规则

- **主色（Primary `#B84B2A`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#2F6F5B` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FAF8F4`，侧栏底色 `#F4F0E8`，卡片表面 `#FFFFFF`，填充浅层 `#F2EEE6`，边框使用 `1px solid #E5DFD5`。
- **文字与语义色**：主文字 `#1C1917`，辅助文字 `#57534E`，成功 `#2F6F5B`、提醒 `#B45309`、危险 `#B91C1C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「人文衬线标题」。
- **字号与行高**：正文基准 `15.5px`，多行中文行高保持 `1.7`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 严禁使用冷蓝紫赛博发光特效，坚持暖米底色 `#FAF8F4` 与陶土红 `#B84B2A` 的人文克制感
- 大标题使用衬线体，正文保持舒适的 1.7 行高
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-claude`）与按钮圆角（`10px`）。