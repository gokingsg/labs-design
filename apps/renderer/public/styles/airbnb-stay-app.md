---
version: alpha
name: "Airbnb 沉浸房源探索 APP"
description: "参考 Airbnb iOS 的高留白旅行探索设计规范：悬浮搜索胶囊、横向分类图标条与全宽大圆角实景房源卡片。"
colors:
  primary: "#FF385C"
  primaryText: "#FFFFFF"
  secondary: "#008A05"
  background: "#FFFFFF"
  surface: "#FFFFFF"
  surfaceMuted: "#F7F7F7"
  sidebar: "#FFFFFF"
  text: "#222222"
  textSecondary: "#717171"
  border: "#EBEBEB"
  success: "#008A05"
  warning: "#E07912"
  danger: "#C13515"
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
  lg: "20px"
components:
  page:
    layout: "app-airbnb"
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
    shadow: "0 6px 20px rgba(0,0,0,0.08)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Airbnb iOS](https://www.airbnb.com)（CC0 / 自有提炼）
- **布局骨架**：悬浮搜索房源流（`layout: app-airbnb`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `20px`
- **整体气质**：明亮通透、以空间大图与信任感为核心。纯白背景上突出悬浮胶囊搜索与珊瑚红品牌点缀，价格与评分一眼可读。
- **版式要点**：顶部悬浮搜索胶囊 + 横向分类图标条 + 大圆角房源卡片（含收藏心形与评分）+ 底部居中深色「地图」浮钮 + 5 格 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#FF385C`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#008A05` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#FFFFFF`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F7F7F7`，边框使用 `1px solid #EBEBEB`。
- **文字与语义色**：主文字 `#222222`，辅助文字 `#717171`，成功 `#008A05`、提醒 `#E07912`、危险 `#C13515`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 珊瑚红主色仅用于品牌激活态、收藏心形与主行动按钮，避免大面积铺底
- 房源卡片封面保持 4:3 或 1:1 大圆角比例，价格使用加粗等宽数字
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-airbnb`）与按钮圆角（`999px`）。