---
version: alpha
name: "Revolut 现代数字银行 APP"
description: "参考 Revolut iOS 的现代移动银行视觉体系：浅灰底、纯白圆角资产卡、4 枚圆形主操作与清晰交易明细。"
colors:
  primary: "#0075EB"
  primaryText: "#FFFFFF"
  secondary: "#191C1F"
  background: "#F5F6F8"
  surface: "#FFFFFF"
  surfaceMuted: "#EBEEF2"
  sidebar: "#F5F6F8"
  text: "#191C1F"
  textSecondary: "#6B7280"
  border: "#E5E7EB"
  success: "#00A859"
  warning: "#F59E0B"
  danger: "#E53935"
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
    layout: "app-revolut"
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
    shadow: "0 2px 10px rgba(25,28,31,0.04)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：原生移动 APP 视口（基准宽度 393×852，含顶部状态栏留白与底部 TabBar / Home Indicator 留白）
- **设计来源**：[参考 Mobbin 热门 · Revolut iOS](https://www.revolut.com)（CC0 / 自有提炼）
- **布局骨架**：现代数字银行卡（`layout: app-revolut`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `999px`，卡片圆角 `20px`
- **整体气质**：利落可信、资金数字绝对突出。居中大号总余额与 4 枚圆形高频操作形成强操作效率，下方流水层次分明。
- **版式要点**：顶部币种切换胶囊 + 居中大号资产余额 + 4 枚圆形快捷操作（充值/转账/明细/更多）+ 实时交易白卡 + 底部 TabBar。

## 2. 色彩角色与层级规则

- **主色（Primary `#0075EB`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#191C1F` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F5F6F8`，侧栏底色 `#F5F6F8`，卡片表面 `#FFFFFF`，填充浅层 `#EBEEF2`，边框使用 `1px solid #E5E7EB`。
- **文字与语义色**：主文字 `#191C1F`，辅助文字 `#6B7280`，成功 `#00A859`、提醒 `#F59E0B`、危险 `#E53935`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧字距大标题」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.5`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 金额数字必须使用 tabular-nums 等宽字体，小数位可略缩小形成主次
- 收入用绿色加号标出，普通消费保持深黑中性色，不滥用红色制造焦虑
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`app-revolut`）与按钮圆角（`999px`）。