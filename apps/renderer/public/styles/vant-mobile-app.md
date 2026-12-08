---
version: alpha
name: "Vant 轻量移动应用"
description: "基于有赞开源移动端组件库 Vant 4 的原生感移动应用视觉体系。"
colors:
  primary: "#1989FA"
  primaryText: "#FFFFFF"
  secondary: "#07C160"
  background: "#F7F8FA"
  surface: "#FFFFFF"
  surfaceMuted: "#F2F3F5"
  sidebar: "#FFFFFF"
  text: "#323233"
  textSecondary: "#646566"
  border: "#EBEDF0"
  success: "#07C160"
  warning: "#FF976A"
  danger: "#EE0A24"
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
  md: "10px"
  lg: "14px"
spacing:
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  page:
    layout: "app-feed"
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
    shadow: "0 4px 16px rgba(100,101,102,0.07)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[Vant 4 Mobile](https://vant-ui.github.io/vant)（MIT）
- **布局骨架**：轻量社区信息流（`layout: app-feed`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `14px`
- **整体气质**：轻快、友好、直觉触控。圆润无压迫感，顶部城市与搜索栏配合底部固定 4 格 TabBar。
- **版式要点**：顶部大标题与搜索框 + 分类胶囊 + 柔和投影探店打卡卡片流 + 底部 4 格 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#1989FA`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#07C160` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F7F8FA`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F2F3F5`，边框使用 `1px solid #EBEDF0`。
- **文字与语义色**：主文字 `#323233`，辅助文字 `#646566`，成功 `#07C160`、提醒 `#FF976A`、危险 `#EE0A24`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.55`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 移动端一行不要并排超过 3 个指标卡
- 不使用 PC 端的多列密集数据表，改用结构化信息卡片
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-feed`）与按钮圆角（`999px`）。