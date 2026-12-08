---
version: alpha
name: "Duolingo 游戏化闯关学习 APP"
description: "参考 Duolingo iOS 的游戏化教育设计语言：高饱和活力绿、立体下描边按压按钮与清晰闯关进度节点。"
colors:
  primary: "#58CC02"
  primaryText: "#FFFFFF"
  secondary: "#1CB0F6"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F7F7"
  sidebar: "#FFFFFF"
  text: "#3C3C3C"
  textSecondary: "#777777"
  border: "#E5E5E5"
  success: "#58CC02"
  warning: "#FF9600"
  danger: "#FF4B4B"
typography:
  h1:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "30px"
    fontWeight: "800"
    lineHeight: "1.25"
  h2:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: "800"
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
  sm: "10px"
  md: "14px"
  lg: "18px"
spacing:
  sm: "8px"
  md: "14px"
  lg: "20px"
components:
  page:
    layout: "app-duolingo"
    headingStyle: "display-bold"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "14px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 3px 0 #E5E5E5"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Duolingo iOS](https://www.duolingo.com)（CC0 / 自有提炼）
- **布局骨架**：游戏化闯关路径（`layout: app-duolingo`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `14px`，卡片圆角 `18px`
- **整体气质**：明快友善、即时正反馈拉满。粗圆角字体、3D 厚底按压手感与连胜/能量值徽标，让每天打卡充满成就感。
- **版式要点**：顶部连胜天数/宝石/体力状态栏 + 当前单元彩色横幅卡 + 居中蛇形闯关节点 + 3D 厚底「开始今日练习」按钮 + TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#58CC02`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#1CB0F6` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F7F7F7`，边框使用 `1px solid #E5E5E5`。
- **文字与语义色**：主文字 `#3C3C3C`，辅助文字 `#777777`，成功 `#58CC02`、提醒 `#FF9600`、危险 `#FF4B4B`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 主按钮与课程节点必须保留 4px 深色底部厚度，按下时下沉 2px
- 同一屏只高亮当前待完成的 1 个主节点，避免满屏彩虹杂乱
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-duolingo`）与按钮圆角（`14px`）。