---
version: alpha
name: "精品民宿预订小程序"
description: "面向精品民宿、周末微度假与酒店预订的视觉规范，让目的地氛围与价格透明度平衡。"
colors:
  primary: "#D92B48"
  primaryText: "#FFFFFF"
  secondary: "#0F766E"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F7F7"
  sidebar: "#FFFFFF"
  text: "#222222"
  textSecondary: "#6A6A6A"
  border: "#EBEBEB"
  success: "#0F766E"
  warning: "#B45309"
  danger: "#D92B48"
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
    lineHeight: "1.55"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "6px"
  md: "10px"
  lg: "16px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "20px"
components:
  page:
    layout: "miniapp-travel"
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
    shadow: "0 4px 14px rgba(0,0,0,0.06)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：微信小程序视口（基准宽度 390×844，顶部预留胶囊导航栏安全区，底部安全区留白）
- **设计来源**：参考精品度假民宿预订体验（CC0 / 自有提炼）
- **布局骨架**：画报民宿预订流（`layout: miniapp-travel`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `16px`
- **整体气质**：舒展、有呼吸感、激发向往。纯白底色托起 16px 大圆角房源封面，仅在收藏心标和预订按钮点亮珊瑚玫红。
- **版式要点**：顶部悬浮胶囊搜索条 + 特色标签横滑 + 全宽大图房源卡与星级评分 + 吸底房态按钮。

## 2. 色彩角色与层级规则

- **主色（Primary `#D92B48`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#0F766E` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F7F7F7`，边框使用 `1px solid #EBEBEB`。
- **文字与语义色**：主文字 `#222222`，辅助文字 `#6A6A6A`，成功 `#0F766E`、提醒 `#B45309`、危险 `#D92B48`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 不要在房源图上盖满促销红字贴纸，保持封面干净
- 每晚价格加粗清晰，避免隐藏费用写法
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`miniapp-travel`）与按钮圆角（`999px`）。