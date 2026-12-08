---
version: alpha
name: "Pinterest 视觉瀑布流灵感 APP"
description: "参考 Pinterest iOS 的视觉优先发现流：几乎隐形的顶部导航、双列错落高度大圆角视觉卡片与一键保存红钮。"
colors:
  primary: "#E60023"
  primaryText: "#FFFFFF"
  secondary: "#111111"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F3F3F3"
  sidebar: "#FFFFFF"
  text: "#111111"
  textSecondary: "#767676"
  border: "#EFEFEF"
  success: "#00875A"
  warning: "#D97706"
  danger: "#E60023"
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
    fontSize: "13px"
    fontWeight: "400"
    lineHeight: "1.45"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "8px"
  md: "14px"
  lg: "18px"
spacing:
  sm: "8px"
  md: "10px"
  lg: "16px"
components:
  page:
    layout: "app-pinterest"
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
    shadow: "none"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Pinterest iOS](https://www.pinterest.com)（CC0 / 自有提炼）
- **布局骨架**：双列视觉瀑布流（`layout: app-pinterest`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `999px`，卡片圆角 `18px`
- **整体气质**：图片占满 85% 视线、界面彻底退后。双列错落瀑布流让浏览充满发现感，标志红只在「保存」动作出现。
- **版式要点**：顶部极简下划线频道切换（全部/室内/平面/UI）+ 双列错落视觉卡片（点击红点一键收藏到画板）+ 极简图标 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#E60023`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#111111` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F3F3F3`，边框使用 `1px solid #EFEFEF`。
- **文字与语义色**：主文字 `#111111`，辅助文字 `#767676`，成功 `#00875A`、提醒 `#D97706`、危险 `#E60023`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `13px`，多行中文行高保持 `1.45`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 瀑布流卡片不加厚重边框与阴影，依靠 16px 大圆角和 10px 匀称列距分隔
- 卡片下方文字最多 1 行，避免打断视觉浏览节奏
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-pinterest`）与按钮圆角（`999px`）。