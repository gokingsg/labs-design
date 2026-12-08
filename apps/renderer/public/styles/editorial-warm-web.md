---
version: alpha
name: "暖纸智识工作台"
description: "温暖石灰纸底、人文衬线大标题与陶土红交互焦点的编辑型界面系统。"
colors:
  primary: "#C96442"
  primaryText: "#FFFFFF"
  secondary: "#2E7D4F"
  background: "#FAF9F5"
  surface: "#FFFFFF"
  surfaceMuted: "#F2EFE9"
  sidebar: "#FAF9F5"
  text: "#191918"
  textSecondary: "#6B6963"
  border: "#E6E3DA"
  success: "#2E7D4F"
  warning: "#C67D28"
  danger: "#C43E3E"
typography:
  h1:
    fontFamily: "Georgia, 'Songti SC', 'STSong', 'Noto Serif SC', serif"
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
    lineHeight: "1.68"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "10px"
  lg: "14px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "28px"
components:
  page:
    layout: "topnav-editorial"
    headingStyle: "editorial-serif"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 1px 2px rgba(25,25,24,0.03)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[提炼自编辑型智识工作台（参考 google-labs/design.md）](https://github.com/google-labs-code/design.md)（Apache-2.0 / MIT）
- **布局骨架**：顶栏大标题画廊（`layout: topnav-editorial`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `14px`
- **整体气质**：温润、杂志画廊感、充裕留白。去掉传统后台侧栏，用顶部简洁导航 + 衬线大标题 + 2 列大留白纸卡呈现信息。
- **版式要点**：顶部单行导航栏 + 居中宽幅阅读容器（960px）+ 胶囊主按钮 + 双列宽松卡片网格。

## 2. 色彩角色与层级规则

- **主色（Primary `#C96442`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#2E7D4F` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FAF9F5`，侧栏底色 `#FAF9F5`，卡片表面 `#FFFFFF`，填充浅层 `#F2EFE9`，边框使用 `1px solid #E6E3DA`。
- **文字与语义色**：主文字 `#191918`，辅助文字 `#6B6963`，成功 `#2E7D4F`、提醒 `#C67D28`、危险 `#C43E3E`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「人文衬线标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.68`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止混入冰冷的纯蓝链接色或纯灰 `#EEEEEE`
- 避免厚重投影与密集表格，优先用舒展卡片排版
- 不使用科技霓虹色
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`topnav-editorial`）与按钮圆角（`999px`）。