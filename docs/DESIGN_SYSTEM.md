# Muselo 设计系统

代码位于 `lib/theme/tokens/`，入口 `tokens.dart`。主题脚本（`assets/themes/*.js` 与导入的主题脚本，见 `docs/theme-plugin.md`）是唯一的色彩来源，令牌只是其上的语义层。

```dart
import 'package:muselo/theme/tokens/tokens.dart';

final c = context.colors;                       // 或 theme.tokens
MuseloText(title, size: MuseloType.ptText, color: c.labelSecondary);
Padding(padding: EdgeInsets.all(MuseloSpace.lg));
AnimatedOpacity(duration: MuseloMotion.of(context, MuseloMotion.standard), ...);
```

## 配色 `MuseloColors`

| 令牌 | 用途 | 来源 |
|---|---|---|
| `accent` | 可点文字、选中态、进度、开关 | `c-primary-font`，对比度兜底 ≥4.5:1 |
| `accentSolid` / `onAccent` / `accentGlow` | 播放键等实色主按钮 | `c-primary`；前景自动取白或深色中对比更高者 |
| `accentWash` | 玻璃里的选中色块、滑块光晕 | `c-primary-alpha-700/800` |
| `accentContainer` | 浅底按钮、标签 | `c-button-background` |
| `label` / `labelSecondary` / `labelTertiary` / `labelDisabled` | 文字四级 | `c-font` / `c-font-label`（兜底 ≥4.5:1）/ iOS 三级（≥3:1） |
| `background` | 对比度参考面 | `c-content-background` |
| `surface` / `surfaceStroke` | 滚动内容中的磨砂卡片 | 固定半透明白 |
| `inputFill` / `border` / `selectedBackground` | 输入框、主题描边、选中行 | `c-primary-input-background` / `c-border-background` / `c-primary-background-active` |
| `fill` / `controlTrack` / `highlight` / `separator` | 中性填充、未激活轨道、按下高亮、发丝线 | iOS 系统色 |
| `destructive` / `success` / `warning` | 状态色 | iOS 系统色（明暗两套） |
| `scrim` / `drawerScrim` / `shadow` / `artworkShadow` | 遮罩与投影 | 固定 |
| `toastBackground` / `onToast` | 提示条 | 固定 |
| `badgePrimary/Secondary/Tertiary` | 音质、来源徽标 | `c-badge-*`，兜底 ≥4.5:1 |

**对比度兜底**：主题给出的颜色已达标时原样使用。不达标时逐步混向主文字色，直到达标为止。旧版浅色主题的 `c-450` 次级文字只有约 2.8:1，现在统一提升到 4.5:1；绿、橙、粉等主题的强调色也会相应加深。Muselo 三套品牌主题本身已达标，颜色不变。`test/theme_tokens_test.dart` 对全部内置主题校验这些阈值。

## 字体 `MuseloType`

各级别只提供 `pt*` 设计值，传给 `MuseloText(size:)` 或 `MuseloIcon(size:)` 这类自身会缩放的组件。

| 级别 | pt | 用途 |
|---|---|---|
| display | 34 | 页面大标题 |
| title1 / title2 / title3 | 28 / 22 / 20 | 详情标题、弹窗标题、分区标题 |
| heading | 18 | 页面内强调标题 |
| body | 17 | iOS 正文（设置行、弹层） |
| callout / subhead | 16 / 15 | 强调说明、次级正文 |
| text | 14 | 紧凑列表正文、按钮 |
| label | 13 | 紧凑列表次级 |
| caption / caption2 | 12 / 11 | 说明、时间戳 |
| micro | 10 | 徽标、角标（最小字号） |

字重：`regular 400 / medium 500 / semibold 600 / bold 700`。时长、计数等数字使用等宽数字（`FontFeature.tabularFigures()`）。

## 间距 `MuseloSpace`（4pt 网格）

`hair 2 · xs 4 · sm 8 · md 12 · lg 16 · xl 20 · xxl 24`，另有 `gutter`（页面边距 16）。

有一处例外：从 RN 1:1 移植的紧凑列表保留原版 5/10/15 节奏，包括歌曲行、排行榜、歌单网格、多选栏和菜单框。不要把它们改到 4pt 网格上。

## 圆角 `MuseloRadius` / 尺寸

圆角：`md 12 · group 14 · panel 24`，卡片与玻璃一律用超椭圆。图标 `MuseloIconSize`：`sm 15 · md 17 · lg 22`。控件 `MuseloSize`：最小点按目标 44，玻璃圆按钮与胶囊按钮 40，紧凑按钮 32。`GlassIconButton` 的视觉直径小于 44 时，点按区域会自动扩到 44。

## 动效 `MuseloMotion`

| 令牌 | 时长 | 场景 |
|---|---|---|
| `fast` | 180ms | 导航栏折叠、跟手变化 |
| `control` | 220ms | 开关、选中态 |
| `standard` | 300ms | 淡入淡出、列表滚动定位、下拉 |
| `indicator` | 300ms + `indicatorCurve`(easeOutBack) | 分段控件、底部导航胶囊的选中块 |
| `emphasized` | 420ms + `emphasizedCurve` | 页面转场、sheet（`springCurve`） |
| `exit` | 260ms + `exitCurve` | 离场比入场快 |

系统开启「减弱动态效果」时，`MuseloMotion.of(context, d)` 返回 0，`IosSheetRise` 不再上滑，评论页切换标签改为直接跳页。

与原版逐帧对齐的动画不走令牌，包括搜索提示 60Hz 帧表、`bar_animation`、`MuseloModal` 淡入和 `TouchableOpacity` 150ms 回弹。

## 兼容层

`IosType`、`IosMetrics`、`IosColors`、`IosMotion`（`lib/components/ios/ios_theme.dart`）以及 `MuseloGlass`（`lib/components/glass/glass.dart`）保留原有名字，数值改为委托给令牌。新代码优先直接使用 `Muselo*` 令牌。

## 不在令牌管辖范围内

- 与原版逐像素对齐的几何：`menu_frame`、`view_border`、`native_*`、`bar_animation`、`search_tip_list`、`view_measurement`、`checkbox`、`icon.dart` 行高。
- 生成文件：内置主题是 `assets/themes/*.js` 主题脚本（品牌极光背景图由 `tool/generate_muselo_themes.py` 渲染）；改完主题脚本后运行 `node tool/render_builtin_themes.mjs` 刷新测试夹具。`lib/theme/initial_theme.dart` 是启动时的同步默认主题，生成它的迁移期脚本已删除，需要时直接手改。
