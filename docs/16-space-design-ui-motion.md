# 16 · SpaceDesign UI 与动效还原报告

> 2026-12-02。回答两个问题:RE 能不能看到 SpaceDesign 的 UI 是怎么写的?好看的组件与动效能不能搬?
> 结论:**源码拿不回来,但"组件组合 + 动效参数 + 资源名"可以高置信度还原**;本轮已把动效系统落进原生壳。

## 1. 能力边界(先说清楚)

| 能还原 | 依据 | 置信度 |
|---|---|---|
| 有哪些 View / 组件 | Swift 符号表(`_$s10SpaceProto*`),31 个 View + 43 个组件 | 高(直接观测) |
| 组件内部由哪些 SwiftUI 修饰符组成 | 泛型类型元数据完整编码了修饰符链(见 §2) | 高(直接观测) |
| 使用了哪些动效原语 | 符号:`Animation.spring(...)`、`AnyTransition`、`onHover`、`symbolEffect`、自定义 `PressableStyle` | 高 |
| 动效时长与曲线 | 内嵌设计系统 CSS 令牌(120–360ms、cubic-bezier) | 中—高(设计系统即产品基准) |
| 颜色 / 圆角 / 字号 | 现有 `theme.css`/`system.css`(Figma 母版 27:906 / 27:840) | 高(团队已对齐) |
| 具体数值(spring 参数、逐帧曲线) | 反汇编常量(需逐函数分析;本轮未穷尽) | 中 |
| 原始 SwiftUI 源码 | 不可得(编译后无源码) | — |

**关键认知**:SwiftUI 的 `body` 会被编译器展开成一长串泛型,而**这串泛型本身就是一棵可读的视图树**。例如符号里直接能读出 `HStack<Image+Text+Spacer>`、`padding`、`background(RoundedRectangle)`、`overlay(StrokeBorder)`、`buttonStyle(PressableStyle)`、`animation(_, value:)`、`onHover`。这就是我们"复刻"的最强依据。

## 2. 组件组合的实证(从符号读出)

### 2.1 `StudioButton`(按钮/芯片)

符号 `…buttonStyleyQrqd__AA06ButtonG0Rd__lFQOyAA0H0Vy…` 可读出:

```
HStack(Image(font=…, frame) + Text + Spacer)
  .foregroundStyle(Color)
  .padding(...)
  .background(RoundedRectangle)
  .overlay(StrokeBorderShapeView)
  .buttonStyle(PressableStyle)          ← 自定义按压反馈
  .animation(Animation?, value: Bool)    ← 按压状态动画
  .onHover { … }                         ← 悬停态
```

结论:SpaceDesign 的按钮是**"描边圆角 + 悬停 + 按压动画"**三件套,不是系统默认按钮。

### 2.2 页面骨架

- `PageTabs<Platform?>`、`TabSearchField`、`WindowDragArea`(自定义视图,作为背景用于拖动窗口);
- `StudioSection`、`StudioChipBar`、`StyleCardPicker`、`StyleMixPanel`、`CreateRefsSection`;
- `TransformAnimation`(自定义视图,带 `Kind` 枚举)、`DeviceFramedPreview`(iPhone mockup);
- `AnimationModifier<MyStylesView.DrawerSection>`(抽屉切换动画)、`contentTransition`(内容切换)。

### 2.3 系统动效原语(符号层)

`Animation.spring(response:dampingFraction:blendDuration:)`、`AnyTransition.opacity/scale/move/combined`、`_ScaleEffect`、`_OpacityEffect`、`_RotationEffect`、`_HoverRegionModifier`、`_AnimationModifier`、`ContentTransition.symbolEffect`、`BounceSymbolEffect`、`ReplaceSymbolEffect`、`_DiscreteSymbolEffectModifier<CheckoutModel.Phase>`。

## 3. 动效令牌(来自内嵌设计系统)

SpaceDesign 内嵌的设计系统页面给出了完整动效语言(与 SwiftUI 侧的 spring/hover 一致):

| 项 | 值 |
|---|---|
| 时长 | 120ms(快)/ 200ms(基准)/ 240ms(toast)/ 360ms(入场) |
| 标准缓动 | `cubic-bezier(0.2, 0, 0, 1)` |
| 按压回弹 | `cubic-bezier(0.34, 1.56, 0.64, 1)`,160ms |
| 悬停抬升 | `translateY(-3px) scale(1.01)`,250ms |
| 分段滑块 | 220ms `cubic-bezier(0.2, 0.9, 0.3, 1)` |
| 入场 | 位移 + 淡入,stagger 45–50ms |
| 弹层 | `scale(0.92→1) + opacity`,200ms |

## 4. 已落地到原生壳(本轮代码)

`apps/macos/Sources/LabsDesign/DesignSystem.swift` 新增 `LabsMotion`:

| 令牌 | 实现 |
|---|---|
| `easeOut` / `easeOutFast` | `timingCurve(0.2, 0, 0, 1)`,200ms / 120ms |
| `press` | `spring(response: 0.32, dampingFraction: 0.65)` |
| `hover` | `timingCurve(0.2, 0, 0, 1)`,250ms |
| `segmented` | `timingCurve(0.2, 0.9, 0.3, 1)`,220ms |
| `toast` | `timingCurve(0.2, 0, 0, 1)`,240ms |

组件升级:

1. **按钮按压**:缩放 0.97 + 主按钮轻微压暗,spring 回弹;开启"减少动效"时自动关闭;
2. **项目卡片悬停**:上移 3pt、放大 1.01、浮现阴影,250ms;
3. **分段控件**:白色滑块用 `matchedGeometryEffect` 滑动,220ms;
4. **侧栏行悬停**:浅底 120ms;
5. **Toast**:上浮 + 淡入。

界面规范新增「动效」页签,列出令牌与交互样例,供评审与后续 agent 对齐。

## 5. 还差什么(要你给一个条件)

1. **像素与逐帧**:需要启动 SpaceDesign 截图/录屏(屏幕录制权限)。拿到后可以标定:边缘圆角半径、字号、间距、层叠与阴影、真实弹层尺寸;
2. **精确 spring 参数**:需要逐个反汇编 `Animation.spring` 调用点,读常量;我可以对 thin arm64 切片做定点分析(之前 Ghidra 导入超时,改用 otool 定点反汇编可行);
3. **自定义组件内部**:`PressableStyle`、`TransformAnimation`、`WindowDragArea` 的 body 需要定点反汇编才能拿到具体数值与实现细节。

## 6. 组件清单状态

| 类别 | 已还原 | 待还原 |
|---|---|---|
| 基础控件 | LabsButton(按压/悬停)、Chip、Segmented(滑块)、TextField、Badge、Toast | 图标按钮组、开关、下拉 |
| 容器 | Panel、Toolbar、PageScaffold、Sidebar(row/group/footer) | 抽屉、弹层容器 |
| 复杂组件 | 项目卡(悬停抬升)、模板卡 | 风格卡预览、设备框预览、画布缩略图 |
| 动效 | 按压、悬停、分段、Toast、入场令牌 | 抽屉切换、symbol 效果、页面转场 |
