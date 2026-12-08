---
version: alpha
name: "Spotify 暗夜流媒体音乐 APP"
description: "参考 Spotify iOS 的暗夜流媒体设计体系：深炭黑背景、胶囊筛选、紧凑快捷网格与悬浮迷你播放器。"
colors:
  primary: "#1DB954"
  primaryText: "#08120B"
  secondary: "#60A5FA"
  background: "#121212"
  surface: "#1E1E1E"
  surfaceMuted: "#282828"
  sidebar: "#121212"
  text: "#FFFFFF"
  textSecondary: "#B3B3B3"
  border: "#2A2A2A"
  success: "#1DB954"
  warning: "#F59E0B"
  danger: "#F15E6C"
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
    fontSize: "13.5px"
    fontWeight: "400"
    lineHeight: "1.45"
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
  md: "12px"
  lg: "18px"
components:
  page:
    layout: "app-spotify"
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
    shadow: "none"
    style: "filled-dark"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Spotify iOS](https://open.spotify.com)（CC0 / 自有提炼）
- **布局骨架**：暗夜流媒体音频（`layout: app-spotify`）
- **表面质感**：深色阶分层（`style: filled-dark`），按钮圆角 `999px`，卡片圆角 `14px`
- **整体气质**：低光沉浸、专辑色彩做主角。深炭黑承载丰富封面图，绿色主色只在播放按钮与选中胶囊出现，层次克制。
- **版式要点**：顶部头像与分类胶囊 + 2×2 最近常听紧凑网格 + 横向推荐歌单 + 悬浮带色底迷你播放条（可点播放/暂停）+ 暗色 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#1DB954`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#08120B`。次强调色 `#60A5FA` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#121212`，侧栏底色 `#121212`，卡片表面 `#1E1E1E`，填充浅层 `#282828`，边框使用 `1px solid #2A2A2A`。
- **文字与语义色**：主文字 `#FFFFFF`，辅助文字 `#B3B3B3`，成功 `#1DB954`、提醒 `#F59E0B`、危险 `#F15E6C`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `13.5px`，多行中文行高保持 `1.45`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 绿色播放按钮上的图标必须使用纯黑 `#08120B` 保证高对比度
- 卡片之间靠深灰阶差区分，不使用亮白色粗边框
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-spotify`）与按钮圆角（`999px`）。