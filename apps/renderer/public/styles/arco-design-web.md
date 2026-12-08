---
version: alpha
name: "Arco Design 字节中台"
description: "源自字节跳动 Arco Design 的桌面中台视觉规范，强调冷灰色阶对比与柔和悬浮卡片。"
colors:
  primary: "#165DFF"
  primaryText: "#FFFFFF"
  secondary: "#722ED1"
  background: "#F2F3F5"
  surface: "#FFFFFF"
  surfaceMuted: "#F2F3F5"
  sidebar: "#FFFFFF"
  text: "#1D2129"
  textSecondary: "#4E5969"
  border: "#E5E6EB"
  success: "#00B42A"
  warning: "#FF7D00"
  danger: "#F53F3F"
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
  sm: "2px"
  md: "4px"
  lg: "10px"
spacing:
  sm: "8px"
  md: "16px"
  lg: "20px"
components:
  page:
    layout: "sidebar-light"
    headingStyle: "compact-ui"
    bgPattern: "none"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primaryText}"
    borderRadius: "4px"
  card:
    backgroundColor: "{colors.surface}"
    borderColor: "{colors.border}"
    borderRadius: "{rounded.lg}"
    shadow: "0 4px 16px rgba(29,33,41,0.06)"
    style: "soft-shadow"
---

## 1. 视觉气质与布局骨架

- **目标平台**：桌面响应式网页（推荐基准宽度 1280px，流式自适应）
- **设计来源**：[Arco Design](https://arco.design)（MIT）
- **布局骨架**：标准侧栏中台（`layout: sidebar-light`）
- **表面质感**：轻阴影悬浮（`style: soft-shadow`），按钮圆角 `4px`，卡片圆角 `10px`
- **整体气质**：理性、韵律、轻盈。全白侧栏与 `#F2F3F5` 灰底靠柔和投影建立层次，表单输入框默认无边框浅灰填充。
- **版式要点**：白色轻侧栏 + 柔和投影白卡 + 浅灰填充搜索与标签栏，按钮保持 4px 利落转角。

## 2. 色彩角色与层级规则

- **主色（Primary `#165DFF`）**：用于主行动按钮、激活状态与核心焦点，按钮文字固定使用 `#FFFFFF`。次强调色 `#722ED1` 用于点缀徽标或次级指标。
- **画布、侧栏与容器**：页面底色 `#F2F3F5`，侧栏底色 `#FFFFFF`，卡片表面 `#FFFFFF`，填充浅层 `#F2F3F5`，边框使用 `1px solid #E5E6EB`。
- **文字与语义色**：主文字 `#1D2129`，辅助文字 `#4E5969`，成功 `#00B42A`、提醒 `#FF7D00`、危险 `#F53F3F`。

## 3. 中文（CJK）排版与数字规范

- **中文字体栈**：`-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', 'Noto Sans SC', system-ui, sans-serif`，标题性格为「紧凑工具字阶」。
- **字号与行高**：正文基准 `14px`，多行中文行高保持 `1.57`（不少于 1.5）。
- **数字对齐**：所有指标数字、金额、编号、时间列统一启用 `font-variant-numeric: tabular-nums`。

## 4. 反 AI 味约束清单（Agent 生成原型必读）

- 输入框优先用 `#F2F3F5` 填充底色，聚焦再显主色描边
- 卡片外层少用生硬深边框，靠柔影与色差建立边界
- 严禁混入大面积霓虹渐变背景
- 严禁使用任何 Emoji 充当导航图标、KPI 图标或状态标记，一律使用 `1.5px` 线性内联 `<svg>`。
- 严格遵循上方 YAML 的精确色值、布局骨架（`sidebar-light`）与按钮圆角（`4px`）。