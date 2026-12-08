---
version: alpha
name: "Vercel 极简几何官网"
description: "参考 Vercel 官网的极简几何规范：1px 建筑网格线框、高对比黑白排版与实时构建/边缘分发动态展示卡片。"
colors:
  primary: "#111111"
  primaryText: "#FFFFFF"
  secondary: "#0070F3"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#FAFAFA"
  sidebar: "#FAFAFA"
  text: "#111111"
  textSecondary: "#555555"
  border: "#EAEAEA"
  success: "#0D9488"
  warning: "#D97706"
  danger: "#E11D48"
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
    fontSize: "15px"
    fontWeight: "400"
    lineHeight: "1.6"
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
    layout: "site-vercel"
    headingStyle: "tight-display"
    bgPattern: "dots"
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

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Vercel Site](https://vercel.com)（CC0 / 自有提炼）
- **布局骨架**：极简几何官网（`layout: site-vercel`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `14px`
- **整体气质**：建筑级精密、干净利落。完全舍弃多余阴影，依靠 1px 网格十字准星、纯黑主按钮与局部蓝绿实时动效传达工程速度感。
- **版式要点**：细线框网格容器 + 居中大字首屏与黑白双按钮 + 紧贴网格线的 3 格动态终端/部署/边缘节点卡片。

## 2. 色彩角色与层级规则

- **主色（Primary `#111111`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#0070F3` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FAFAFA`，卡片表面 `#FFFFFF`，填充浅层 `#FAFAFA`，边框使用 `1px solid #EAEAEA`。
- **文字与语义色**：主文字 `#111111`，辅助文字 `#555555`，成功 `#0D9488`、提醒 `#D97706`、危险 `#E11D48`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 避免使用柔和重阴影或大面积彩色底块，保持 1px 锐利边框与网格对齐
- 强调色仅用于状态指示点、构建进度条与代码高亮
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-vercel`）与按钮圆角（`999px`）。