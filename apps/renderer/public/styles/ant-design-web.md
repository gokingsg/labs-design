---
version: alpha
name: "Ant Design 企业中台"
description: "基于 Ant Design 5 Design Token 体系的企业级桌面网页设计规范。"
colors:
  primary: "#1677FF"
  primaryText: "#FFFFFF"
  secondary: "#13C2C2"
  background: "#F5F5F5"
  surface: "#FFFFFF"
  surfaceMuted: "#FAFAFA"
  sidebar: "#001529"
  text: "#1F1F1F"
  textSecondary: "#595959"
  border: "#D9D9D9"
  success: "#52C41A"
  warning: "#FAAD14"
  danger: "#FF4D4F"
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
    lineHeight: "1.57"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: "400"
    lineHeight: "1.5"
rounded:
  sm: "4px"
  md: "6px"
  lg: "8px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  page:
    layout: "sidebar-light"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "6px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 1px 2px rgba(0,0,0,0.03)"
    style: "structured"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[Ant Design 5.x](https://ant.design)（MIT）
- **布局骨架**：标准侧栏中台（`layout: sidebar-light`）
- **表面质感**：规整表格框线（`style: structured`），按钮圆角 `6px`，卡片圆角 `8px`
- **整体气质**：确定性、规整、高密度。经典 `#001529` 深蓝侧栏配 `#F5F5F5` 灰底白卡与 `6px` 按钮，适合字段密集的企业管理后台。
- **版式要点**：左侧固定深蓝导航栏（210px）配右侧标准表格工作区，表头浅灰填充，按钮与输入框高度 32px。

## 2. 色彩角色与层级规则

- **主色（Primary `#1677FF`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#13C2C2` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F5F5F5`，侧栏底色 `#001529`，卡片表面 `#FFFFFF`，填充浅层 `#FAFAFA`，边框使用 `1px solid #D9D9D9`。
- **文字与语义色**：主文字 `#1F1F1F`，辅助文字 `#595959`，成功 `#52C41A`、提醒 `#FAAD14`、危险 `#FF4D4F`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.57`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 禁止使用超过 12px 的夸张大圆角或彩色弥散阴影
- 正文基准字号固定 14px，保持紧凑信息密度
- 状态标签使用语义圆点或浅底框，不用 emoji 图标
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`sidebar-light`）与按钮圆角（`6px`）。