# Muselo 主题插件（API v1）

简体中文 | [English](./en/theme-plugin.md)

Muselo 的每个外观主题都是一个 JavaScript 脚本。脚本只负责「由用户选项算出主题数据」，界面由 Muselo 统一绘制。内置的 15 个主题在 `assets/themes/`，可以直接拿来当模板。

## 运行方式

- 每次 describe 或 render 都在一个全新的 QuickJS 上下文里进行。宿主先执行 `assets/script/theme-runtime.js`，再执行主题脚本。
- 沙盒里只能做纯计算：没有网络、文件、定时器，也没有 `require` 或 `import`。`console.*` 是空实现。
- 单个任务超过 3 秒会被终止，内存上限 32 MB。脚本不能超过 1 MB。
- 结果会缓存。describe 按脚本哈希缓存；render 按脚本、选项、深浅色、平台和语言缓存。render 应是纯函数，相同输入必须给出相同输出。

## 脚本结构

```js
/**
 * @name 晴空
 * @name:zh-tw 晴空
 * @name:en-us Clear Sky
 * @id clear_sky
 * @version 1.0.0
 * @author 你的名字
 * @description 浅色主题，蓝色强调
 * @homepage https://example.com
 */

muselo.defineTheme({
  appearance: 'light',            // light | dark | both
  options: [
    muselo.options.accent('#2f7cf6'),
    muselo.options.background({ opacity: 0.92 }),
    muselo.options.typography(),
  ],
  render(ctx) {
    const o = ctx.options
    const palette = muselo.palette.build({
      primary: o.accent,
      ...muselo.palette.ramps(o.accent),
      grey: muselo.palette.greys('#ffffff', '#141414'),
    })
    return {
      palette,
      background: {
        main: muselo.color.alpha('#ffffff', o.surfaceOpacity),
        image: o.wallpaperImage || null,
      },
      typography: muselo.typography.fromOptions(o),
    }
  },
})
```

头部注释必须是文件里的第一个块注释，其中 `@name` 必填。说明如下：

- `@name:zh-tw`、`@name:en-us` 这类带语言后缀的标签给出各语言名称。
- `@description` 同样可以带语言后缀。
- `@id` 决定导入后的身份。导入的主题 id 为 `ext_<@id>`；再次导入 `@id` 相同的脚本会原地更新，并保留用户已有的设置。没有 `@id` 时，按名称和作者生成。

## `muselo.defineTheme(def)`

每个脚本只能调用一次。

| 字段 | 说明 |
| --- | --- |
| `appearance` | `light`、`dark` 或 `both`。决定主题出现在哪一侧的列表里；`both` 时两侧都出现，`ctx.dark` 告诉你当前渲染哪一侧。 |
| `options` | 选项定义数组，可以嵌套数组（会被展开）。Muselo 据此自动生成设置界面。 |
| `render(ctx)` | 返回主题数据（见下文）。 |

`ctx` 的内容：

- `dark`
- `options`：已校正的选项值，非法值会被换成默认值。
- `platform`：`android`、`ios`、`windows` 或 `linux`。桌面版（`windows`、`linux`）用鼠标操作、窗口可自由缩放，界面按设计尺寸 1:1 显示；只区分 `ios` 与其他值的脚本在桌面上走非 iOS 分支。
- `locale`：例如 `zh-cn`。
- `apiVersion`

## 选项

所有选项都有以下通用字段：

- `type`、`key`（必填）
- `label`、`description`：字符串，或用 `muselo.L(简体, 繁体, 英文)` 生成的多语言对象。
- `section`：分组。`color`、`background`、`typography`、`buttons`、`shape`、`glass`、`motion`、`controls`、`player` 使用内置标题；也可以写任意多语言文本。
- `default`

| type | 额外字段 | 值 | 界面 |
| --- | --- | --- | --- |
| `color` | | `rgb()` / `rgba()` 字符串 | 取色器（色相、饱和度、亮度、十六进制、常用色） |
| `switch` | | 布尔 | 开关 |
| `select` | `items: [{value, label}]` | 字符串 | 操作列表 |
| `slider` | `min`、`max`、`step`、`format: 'percent'` | 数字 | 滑杆，松手生效 |
| `text` | `placeholder`、`maxLength` | 字符串 | 输入框 |
| `image` | | `file:<名称>` 或空字符串 | 从相册或文件选图 |

内置的选项预设：

- `muselo.options.accent(默认色)`：key 为 `accent`。
- `muselo.options.background({ wallpaper, opacity })`：key 为 `wallpaper`（仅 `wallpaper: true` 时提供）、`wallpaperImage` 和 `surfaceOpacity`。
- `muselo.options.typography()`：key 为 `fontFamily` 和 `textScale`。
- `muselo.options.buttons({ shape, fill })`：key 为 `buttonShape` 和 `buttonFill`。
- `muselo.options.shape({ radius, spacing })`：key 为 `cornerRadius`（0～2）和 `spacing`（`compact` / `regular` / `relaxed`）。
- `muselo.options.glass({ style, blur, density })`：key 为 `glassStyle`（`glass` / `plain` / `flat`）、`glassBlur`（0～40）和 `glassDensity`（-1～1）。
- `muselo.options.motion({ scale, iconStyle })`：key 为 `motionScale`（`0` 关闭、`0.7`、`1`、`1.4`）和 `iconStyle`（`default` / `outline` / `fill`）。
- `muselo.options.controls({ chip, headerButtons, headerTiles })`：key 为 `chipStyle`（`tinted` / `solid` / `outline`）、`headerButtons`（`glass` / `plain`）和 `headerTiles`（开关）。
- `muselo.options.player({ progress, lyricDim })`：key 为 `progressStyle`（`ios` / `classic`）和 `lyricDim`（0.2～1）。

## render 返回值

| 字段 | 说明 |
| --- | --- |
| `palette` | 色板，至少要有 `c-primary`，缺少的键由主色自动补齐。完整键集包括：`c-primary` 及各 9 级透明度 `-alpha-100…900`；`c-primary-light-100…1000` 与 `c-primary-dark-100…1000`，每级也各带 9 级透明度；`c-theme`；灰阶 `c-000…c-1000`（共 21 级）。灰阶 `c-850` 是正文色，`c-450` 是次要文字色，`c-primary-light-1000` 是页面底色。 |
| `swatch` | 主题列表里的色块，默认取 `c-theme`。 |
| `dark` | 可省略，默认跟随 `ctx.dark`。 |
| `background.app` | 盖在壁纸上的整体底色。 |
| `background.main` | 列表、卡片等内容底板的颜色。 |
| `background.image` | `asset:<内置壁纸>`、`file:<用户选择的图片>`（来自 image 选项）、`https://…` 或 `null`。 |
| `background.position`、`background.size` | 默认 `center`、`cover`。 |
| `badges.primary`、`badges.secondary`、`badges.tertiary` | 标签色，默认用主色。 |
| `typography` | 建议用 `muselo.typography.build({ family, scale, sizes })` 或 `fromOptions(o)` 生成。`family` 可取 `system`、`serif`、`monospace`、`condensed` 或具体字体名；`scale` 范围 0.7～1.5；`sizes` 可覆盖字号阶梯 `display, title1, title2, title3, heading, body, callout, subhead, text, label, caption, caption2, micro`（单位 pt）。 |
| `buttons` | `muselo.buttons.build()` 或 `fromOptions(o)`：按钮形状、主要 / 次要按钮填充、字重与颜色。 |
| `shape` | `{ radius, spacing }`：全局圆角系数（0 方角～2）与间距密度（0.75～1.35），默认都为 1；也覆盖各页面写死的圆角。 |
| `glass` | `{ blur, density, sheen, stroke, shadow, flat }`：玻璃模糊半径（0～40，默认 16）、着色浓度（-1～1）、光泽 / 描边 / 投影开关；`flat: true` 时不采样背景，改为不透明面板。 |
| `motion` | `{ scale }`：动画时长系数（0～2），0 关闭动画。 |
| `icons` | `{ style }`：`default`（播放控制实心、其余线性）、`outline`（全线性）、`fill`（全实心）。 |
| `controls` | `muselo.controls.build({ chip, headerButtons, headerTiles })` 或 `fromOptions(o)`：筛选标签选中样式（`tinted` 主色淡底、`solid` 主色实底、`outline` 主色描边）、页面顶栏按钮（`glass` 玻璃圆钮、`plain` 纯主色图标）、「我的列表」「排行榜」标题前是否显示彩色图标块。省略时为 iOS 默认：淡底、玻璃圆钮、无图标块。 |
| `player` | `muselo.player.build({ progress, lyricDim })` 或 `fromOptions(o)`：播放详情进度条（`ios` 细条，拖动时变粗；`classic` 带圆点）与非当前歌词行的不透明度（0.2～1，默认 0.6）。 |
| `colors` | 覆盖语义颜色，只写需要改的键：`fill, separator, surface, surfaceStroke, highlight, controlTrack, pressHighlight, labelTertiary, labelDisabled, destructive, success, warning, scrim, sheetScrim, drawerScrim, shadow, artworkShadow, artworkScrim, onArtwork, toast, onToast, searchField, favorite, listDefault, listLove, listTemp, chart, glassTint, lyricActive, lyricInactive, textShadow`（`lyricActive` / `lyricInactive` 为播放详情当前与其余歌词行文字色，`textShadow` 为开启「字体阴影」时的阴影色）。常量 `muselo.colorKeys`。 |
| `code` | 代码查看器配色：`surface, header, border, gutter, gutterBg, plain, comment, docTag, keyword, constant, string, number, func, prop`，默认 GitHub 风格。常量 `muselo.codeKeys`。 |
| `lyric` | `{ played, unplayed, shadow }`：桌面歌词「跟随主题」时的颜色，`played` 默认取强调色。 |

颜色可以写成 `#rgb`、`#rrggbb`、`#rrggbbaa`、`rgb()`、`rgba()`、`hsl()`、`hsla()`，或 `{r,g,b,a}` 对象。

Muselo 会在主题之上再算一层语义颜色。文字与底色对比度不足时，会自动调整到 WCAG 标准，所以主题不会把文字配成看不清的颜色。

## 工具函数

- `muselo.color`：`parse`、`isColor`、`format`、`toHex`、`alpha(c, a)`、`mix(a, b, t)`、`lighten`、`darken`、`luminance`、`contrast`、`equals`、`hsl`、`fromHsl(h, s, l, a)`。
- `muselo.palette`：
  - `build(spec)`：spec 为 `{primary, theme?, light[10], dark[10], grey[21]}`，生成完整色板。
  - `ramps(primary, {dark, end})`：由主色生成两个方向的色阶。
  - `greys(from, to)`
  - `recolor(base, primary, {dark})`：换主色并保留蓝本的端点和灰阶。
  - 常量 `steps`、`alphaSteps`、`greyKeys`。
- `muselo.typography`：`sizes`、`families`、`build`、`fromOptions`。
- `muselo.buttons`、`muselo.shape`、`muselo.glass`、`muselo.motion`、`muselo.icons`、`muselo.controls`、`muselo.player`：各有 `build` 与 `fromOptions(o, extra)`。
- `muselo.L(zhCN, zhTW, enUS)`：生成多语言文本。

## 导入与分发

在「设置 → 外观 → 管理与导入主题」里，可以从链接、剪贴板（链接或脚本全文）或 `.js` 文件导入。导入前，Muselo 会先执行一次 describe 和一次默认选项的 render；任何一步出错都会拒绝导入，并显示错误信息。

从链接导入的主题可以「检查更新」：Muselo 重新下载链接，内容有变化就替换脚本，用户设置保留。

## 本地调试

内置主题可以用 Node 渲染，与 App 里的结果一致：

```sh
node tool/render_builtin_themes.mjs          # 重新生成 test/fixtures/builtin_themes.json
node tool/render_builtin_themes.mjs --check  # 校验夹具是否最新
flutter test test/theme_tokens_test.dart     # 检查每个内置主题的对比度
```

修改内置主题或运行时后，需要重新生成夹具并运行测试。
