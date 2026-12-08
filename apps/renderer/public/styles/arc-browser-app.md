---
version: alpha
name: "Arc 极简空间浏览器 APP"
description: "参考 Arc Search iOS 的新一代移动端浏览器设计：轻盈雾蓝渐变画布、置顶常用磁贴与底部单手搜索胶囊。"
colors:
  primary: "#5B5BD6"
  primaryText: "#FFFFFF"
  secondary: "#EC4899"
  background: "#F3F4FB"
  surface: "#FFFFFF"
  surfaceMuted: "#E8EAF6"
  sidebar: "#F3F4FB"
  text: "#181926"
  textSecondary: "#646881"
  border: "#E0E3F0"
  success: "#16A34A"
  warning: "#D97706"
  danger: "#E5484D"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "20px"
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
    lineHeight: "1.5"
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
  md: "14px"
  lg: "18px"
components:
  page:
    layout: "app-arc"
    headingStyle: "compact-ui"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "999px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 4px 16px rgba(91,91,214,0.08)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Arc Search iOS](https://arc.net)（CC0 / 自有提炼）
- **布局骨架**：雾感空间浏览器（`layout: app-arc`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `20px`
- **整体气质**：轻盈、有空间秩序感、单手顺手。柔和雾感紫蓝底配磨砂白卡片，把搜索和「帮我浏览」放在最易触达的底部。
- **版式要点**：顶部空间切换胶囊（工作/灵感/阅读）+ 4 格置顶常用站点磁贴 + 今日标签卡片列表 + 底部居中搜索与 AI 总结胶囊。

## 2. 色彩角色与层级规则

- **主色（Primary `#5B5BD6`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#EC4899` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F3F4FB`，侧栏底色 `#F3F4FB`，卡片表面 `#FFFFFF`，填充浅层 `#E8EAF6`，边框使用 `1px solid #E0E3F0`。
- **文字与语义色**：主文字 `#181926`，辅助文字 `#646881`，成功 `#16A34A`、提醒 `#D97706`、危险 `#E5484D`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 搜索框固定在屏幕底部而非顶部，贴合单手拇指热区
- 背景仅使用极柔和的低饱和雾感渐变，不喧宾夺主
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-arc`）与按钮圆角（`999px`）。