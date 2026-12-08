---
version: alpha
name: "Linear 极光暗夜官网"
description: "参考 Linear 官网的暗夜产品展示规范：极简顶部导航、高对比居中首屏与带实时动态交互的 Bento 特性卡片墙。"
colors:
  primary: "#5E6AD2"
  primaryText: "#FFFFFF"
  secondary: "#38BDF8"
  background: "#08090A"
  surface: "#121417"
  surfaceMuted: "#1A1D23"
  sidebar: "#0C0D10"
  text: "#F7F8F8"
  textSecondary: "#9BA1A6"
  border: "#23262F"
  success: "#22C55E"
  warning: "#F59E0B"
  danger: "#EF4444"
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
  md: "12px"
  lg: "18px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "28px"
components:
  page:
    layout: "site-linear"
    headingStyle: "tight-display"
    bgPattern: "glow"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "10px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 20px 50px rgba(0,0,0,0.45)"
    style: "hairline"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[参考 Mobbin 热门 · Linear Site](https://linear.app)（CC0 / 自有提炼）
- **布局骨架**：极光暗夜官网（`layout: site-linear`）
- **表面质感**：1px 极细描边（`style: hairline`），按钮圆角 `10px`，卡片圆角 `18px`
- **整体气质**：克制、精密且富有未来感。深黑画布上仅用极细发丝描边和顶部微弱靛紫光晕烘托产品界面，交互流畅如桌面软件。
- **版式要点**：极简毛玻璃顶栏 + 居中大标题与单主按钮 + 下方 3 列动态 Bento 特性卡片（含自动循环的路线图进度、快捷键脉冲与状态流）。

## 2. 色彩角色与层级规则

- **主色（Primary `#5E6AD2`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#38BDF8` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#08090A`，侧栏底色 `#0C0D10`，卡片表面 `#121417`，填充浅层 `#1A1D23`，边框使用 `1px solid #23262F`。
- **文字与语义色**：主文字 `#F7F8F8`，辅助文字 `#9BA1A6`，成功 `#22C55E`、提醒 `#F59E0B`、危险 `#EF4444`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `15px`，多行中文行高保持 `1.6`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止使用厚重纯白实心卡片或高饱和彩虹背景，保持深黑基底与 1px 低透明描边
- 卡片内动效保持平滑克制（cubic-bezier 缓动），避免闪烁或夸张弹跳
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`site-linear`）与按钮圆角（`10px`）。