---
version: alpha
name: "Headspace 暖橙冥想疗愈 APP"
description: "参考 Headspace iOS 的温暖正念视觉体系：低压力奶油底色、饱满圆角卡片、暖橙与晴空蓝几何插画。"
colors:
  primary: "#F47D31"
  primaryText: "#FFFFFF"
  secondary: "#4B8BFF"
  background: "#FFF9F2"
  surface: "#FFFFFF"
  surfaceMuted: "#F7EFE6"
  sidebar: "#FFF9F2"
  text: "#2D2A26"
  textSecondary: "#7A7269"
  border: "#EFE5D9"
  success: "#2E9E6B"
  warning: "#F47D31"
  danger: "#E05252"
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
    lineHeight: "1.6"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "10px"
  md: "16px"
  lg: "24px"
spacing:
  sm: "10px"
  md: "16px"
  lg: "22px"
components:
  page:
    layout: "app-headspace"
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
    shadow: "0 4px 18px rgba(145,105,65,0.08)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Headspace iOS](https://www.headspace.com)（CC0 / 自有提炼）
- **布局骨架**：暖橙正念疗愈卡（`layout: app-headspace`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `24px`
- **整体气质**：温暖、柔软、完全没有紧迫感。大圆角卡片配合缓慢呼吸圆环动画，让用户在打开瞬间放松下来。
- **版式要点**：顶部问候语与今日状态 + 暖橙渐变「今日正念」大卡（内含呼吸圆环与一键播放）+ 睡前/专注课程双列圆角卡 + TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#F47D31`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#4B8BFF` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFF9F2`，侧栏底色 `#FFF9F2`，卡片表面 `#FFFFFF`，填充浅层 `#F7EFE6`，边框使用 `1px solid #EFE5D9`。
- **文字与语义色**：主文字 `#2D2A26`，辅助文字 `#7A7269`，成功 `#2E9E6B`、提醒 `#F47D31`、危险 `#E05252`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止使用纯黑 `#000000` 和冷灰边框，统一使用暖褐文字 `#2D2A26` 与暖米边框
- 卡片圆角保持 20 到 24px 的柔和弧度，避免尖锐直角
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-headspace`）与按钮圆角（`999px`）。