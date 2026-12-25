import '../../components/doc/doc_model.dart';

// 主题脚本编写说明的正文数据（API v1），内容须与 assets/script/theme-runtime.js 的实际行为保持一致。
// 段落中用反引号包住的片段会渲染为行内代码。

const themeDocIntro = <DocBlock>[
  DocText(
    'Muselo 的每个外观主题都是一个 JavaScript 脚本，运行在隔离的 QuickJS 沙盒里。'
    '脚本只负责「根据用户选项算出主题数据」：色板、背景、标签色和字体；界面由 Muselo 统一绘制。',
  ),
  DocText('内置的 15 个主题都是这样写成的。下面是一个完整的例子：跟随系统深浅色，并提供色调、不透明底板、壁纸与字体四类设置。'),
  DocCode(_example, title: 'twilight.js'),
  DocNote('把这段脚本复制到剪贴板，在「设置 › 外观 › 管理与导入主题」里选「从剪贴板导入」，就能立刻看到效果。'),
];

const themeDocSections = <DocSection>[
  DocSection('runtime', '运行环境', [
    DocList([
      DocItem('每次读取选项（describe）或渲染（render）都在一个全新的 QuickJS 上下文里进行：先执行内置运行时，再执行主题脚本。'),
      DocItem('沙盒里只能做纯计算：没有网络、文件和定时器，也没有 `require` 或 `import`；`console.*` 是空实现。'),
      DocItem('单个任务超过 3 秒会被终止，内存上限 32 MB；脚本文件不能超过 1 MB。'),
      DocItem('可以使用 ES2020 语法：箭头函数、解构、展开运算符、模板字符串等。'),
    ]),
    DocNote(
      '结果会被缓存：describe 按脚本内容缓存，render 按脚本、选项、深浅色、平台和语言缓存。'
      '所以 `render` 必须是纯函数，相同输入一定给出相同输出，不要使用 `Math.random()` 或当前时间。',
      kind: DocNoteKind.warning,
    ),
  ]),
  DocSection('header', '脚本头部信息', [
    DocText('文件里的第一个块注释是主题的头部信息，其中 `@name` 必填：'),
    DocCode(_header),
    DocList([
      DocItem('`@name`：主题名称，显示在主题列表里。'),
      DocItem('`@name:zh-tw`：带语言后缀的名称，可用后缀有 `zh-cn`、`zh-tw`、`en-us`；没有对应语言时显示 `@name`。'),
      DocItem('`@id`：主题身份。导入后的 id 为 `ext_<@id>`；再次导入同一 `@id` 的脚本会原地更新，并保留用户已有的设置。不写时按名称和作者生成。'),
      DocItem('`@version`：版本号，显示在管理页。'),
      DocItem('`@author`：作者名字。'),
      DocItem('`@description`：一句话说明，同样可以带语言后缀。'),
      DocItem('`@homepage`：主页地址，可不填。'),
    ]),
  ]),
  DocSection('defineTheme', 'muselo.defineTheme', code: true, [
    DocText('声明主题。每个脚本必须调用且只能调用一次：'),
    DocCode(_defineSnippet),
    DocList([
      DocItem('`appearance`：`light`、`dark` 或 `both`，决定主题出现在浅色还是深色一侧的列表里；`both` 时两侧都出现，渲染时用 `ctx.dark` 区分。'),
      DocItem('`options`：选项定义数组，可以嵌套数组（会被展开）。Muselo 据此自动生成主题的设置页面。'),
      DocItem('`render(ctx)`：根据选项返回主题数据，见「render 返回值」。'),
    ]),
    DocEvent('ctx', '`render` 收到的参数，只读：', [
      DocItem('`dark`：当前渲染的是否为深色一侧。'),
      DocItem('`options`：已校正的选项值，以 `key` 为键；缺失或非法的值已换成默认值。'),
      DocItem('`platform`：`android` 或 `ios`。'),
      DocItem('`locale`：界面语言，例如 `zh-cn`。'),
      DocItem('`apiVersion`：主题 API 版本，目前为 `1`。'),
    ], prefix: 'render('),
  ]),
  DocSection('options', '选项', [
    DocText('每个选项都是一个对象，通用字段如下：'),
    DocList([
      DocItem('`type`：选项类型，必填，见下方各类型。'),
      DocItem('`key`：选项键，必填，以字母或下划线开头，同一主题内不能重复；`render` 里用 `ctx.options[key]` 读取。'),
      DocItem('`label`：名称；字符串，或用 `muselo.L()` 生成的多语言文本。'),
      DocItem('`description`：说明文字，可不填。'),
      DocItem('`section`：分组。`color`、`background`、`typography`、`buttons`、`shape`、`glass`、`motion`、`controls`、`player` 使用内置标题，也可以写任意多语言文本。'),
      DocItem('`default`：默认值。'),
    ]),
    DocEvent('color', '颜色，值为 `rgb()` / `rgba()` 字符串。设置页显示取色器（色相、饱和度、亮度、十六进制与常用色）。', [], prefix: 'type: '),
    DocEvent('switch', '开关，值为布尔。', [], prefix: 'type: '),
    DocEvent('select', '单选，值为所选项的 `value` 字符串，设置页以操作列表呈现。', [
      DocItem('`items`：`[{ value, label }]`，不能为空；默认值不在其中时取第一项。'),
    ], prefix: 'type: '),
    DocEvent('slider', '滑杆，值为数字，松手后生效。', [
      DocItem('`min`、`max`：取值范围，`max` 必须大于 `min`。'),
      DocItem('`step`：步长，可不填。'),
      DocItem('`format`：写 `percent` 时按百分比显示。'),
    ], prefix: 'type: '),
    DocEvent('text', '文本，值为字符串。', [
      DocItem('`placeholder`：输入框占位文字。'),
      DocItem('`maxLength`：最大长度。'),
    ], prefix: 'type: '),
    DocEvent('image', '图片，用户从相册或文件选图；值为 `file:<名称>`，未选择时为空字符串，可以直接交给 `background.image`。', [], prefix: 'type: '),
    DocText('自定义选项的写法：'),
    DocCode(_optionsSnippet),
  ]),
  DocSection('presets', 'muselo.options', code: true, [
    DocText('常用选项的预设，直接放进 `options` 数组即可：'),
    DocList([
      DocItem('`muselo.options.accent(默认色)`：强调色取色器，键为 `accent`。'),
      DocItem(
        '`muselo.options.background({ wallpaper, opacity })`：背景设置。键为 `wallpaperImage`（自定义壁纸）和 `surfaceOpacity`（内容底板不透明度，默认取 `opacity`）；'
        '`wallpaper: true` 时另有开关 `wallpaper`，用于显示或隐藏主题自带的壁纸。',
      ),
      DocItem('`muselo.options.typography()`：字体与文字大小，键为 `fontFamily` 和 `textScale`，配合 `muselo.typography.fromOptions()` 使用。'),
      DocItem('`muselo.options.buttons({ shape, fill })`：按钮形状与主要按钮样式，键为 `buttonShape` 和 `buttonFill`，配合 `muselo.buttons.fromOptions()` 使用。'),
      DocItem('`muselo.options.shape({ radius, spacing })`：圆角系数与间距密度，键为 `cornerRadius`（0～2）和 `spacing`（`compact` / `regular` / `relaxed`），配合 `muselo.shape.fromOptions()` 使用。'),
      DocItem('`muselo.options.glass({ style, blur, density })`：玻璃材质，键为 `glassStyle`（`glass` 液态玻璃 / `plain` 无光泽磨砂 / `flat` 扁平不透明）、`glassBlur`（0～40）和 `glassDensity`（-1～1），配合 `muselo.glass.fromOptions()` 使用。'),
      DocItem('`muselo.options.motion({ scale, iconStyle })`：动画速度与图标风格，键为 `motionScale`（`0` 关闭、`0.7`、`1`、`1.4`）和 `iconStyle`，配合 `muselo.motion.fromOptions()` 与 `muselo.icons.fromOptions()` 使用。'),
      DocItem('`muselo.options.controls({ chip, headerButtons, headerTiles })`：控件风格，键为 `chipStyle`（筛选标签选中样式 `tinted` 淡底、`solid` 实底、`outline` 描边）、`headerButtons`（顶栏按钮 `glass` 玻璃圆钮、`plain` 纯主色图标）与 `headerTiles`（列表标题前的彩色图标块），配合 `muselo.controls.fromOptions()` 使用。'),
      DocItem('`muselo.options.player({ progress, lyricDim })`：播放详情风格，键为 `progressStyle`（`ios` 细条、`classic` 带圆点）与 `lyricDim`（非当前歌词行亮度 0.2～1），配合 `muselo.player.fromOptions()` 使用。'),
    ]),
  ]),
  DocSection('render', 'render 返回值', [
    DocText('`render` 返回一个对象，除 `palette` 外都可以省略：'),
    DocList([
      DocItem('`palette`：色板，至少要有 `c-primary`，缺少的键由主色自动补齐。建议用 `muselo.palette.build()` 生成。'),
      DocItem('`swatch`：主题列表里的色块，默认取 `c-theme`。'),
      DocItem('`dark`：是否深色，默认跟随 `ctx.dark`。'),
      DocItem('`background.app`：盖在壁纸上的整体底色。'),
      DocItem('`background.main`：列表、卡片等内容底板的颜色，常用带透明度的颜色透出壁纸。'),
      DocItem('`background.image`：壁纸。可以是 `asset:<内置壁纸>`、`file:<名称>`（来自 image 选项）、`https://` 地址或 `null`。'),
      DocItem('`background.position`、`background.size`：壁纸位置与缩放，默认 `center`、`cover`。'),
      DocItem('`badges`：`primary`、`secondary`、`tertiary` 三种标签色，默认用主色。'),
      DocItem('`typography`：字体，用 `muselo.typography.build()` 或 `fromOptions()` 生成。'),
      DocItem('`buttons`：按钮样式，用 `muselo.buttons.build()` 或 `fromOptions()` 生成；省略时为胶囊形、主色浅底。设置页、弹窗等处的胶囊按钮都按它绘制。'),
      DocItem('`shape`：`{ radius, spacing }`，全局圆角系数（0 方角～2）与间距密度（0.75～1.35）；省略时为 1。'),
      DocItem('`glass`：`{ blur, density, sheen, stroke, shadow, flat }`，导航胶囊、弹窗、按钮等玻璃的模糊半径、着色浓度、光泽 / 描边 / 投影开关与扁平不透明模式；省略时为默认液态玻璃。'),
      DocItem('`motion`：`{ scale }`，全局动画时长系数，0 关闭动画。`icons`：`{ style }`，`default`、`outline`（全线性）或 `fill`（全实心）。'),
      DocItem('`controls`：`{ chip, headerButtons, headerTiles }`，筛选标签选中样式、页面顶栏按钮样式与列表标题图标块开关；省略时为 iOS 默认（淡底标签、玻璃圆钮、无图标块）。'),
      DocItem('`player`：`{ progress, lyricDim }`，播放详情进度条样式与非当前歌词行不透明度；省略时为 iOS 细进度条、60%。'),
      DocItem('`colors`：覆盖语义颜色，键见下方；只写需要改的键，其余保持默认。'),
      DocItem('`code`：代码查看器配色，键为 `surface`、`header`、`border`、`gutter`、`gutterBg`、`plain`、`comment`、`docTag`、`keyword`、`constant`、`string`、`number`、`func`、`prop`；省略时为 GitHub 风格配色。'),
      DocItem('`lyric`：`{ played, unplayed, shadow }`，桌面歌词设为「跟随主题」时使用的颜色；`played` 省略时取强调色。'),
    ]),
    DocText('`colors` 可覆盖的语义颜色：'),
    DocCode(_colorKeys),
    DocText('色板的完整键集：'),
    DocCode(_paletteKeys),
    DocText('颜色可以写成 `#rgb`、`#rrggbb`、`#rrggbbaa`、`rgb()`、`rgba()`、`hsl()`、`hsla()`，或 `{ r, g, b, a }` 对象。'),
    DocNote('Muselo 会在色板之上再算一层语义颜色。文字与底色对比度不足时，会自动调整到 WCAG 标准，所以不必担心文字看不清。'),
  ]),
  DocSection('utils', '工具函数', [
    DocText('运行时在全局对象 `muselo` 上提供以下工具：'),
    DocEvent('color', '颜色计算，参数接受上文任意颜色写法，返回 `rgb()` / `rgba()` 字符串。', [
      DocItem('`parse(c)`：解析为 `{ r, g, b, a }`；`isColor(c)` 判断能否解析。'),
      DocItem('`format(c)`、`toHex(c)`：转成 `rgb()` / `rgba()` 或十六进制字符串。'),
      DocItem('`alpha(c, a)`：设置透明度，`a` 取 0～1。'),
      DocItem('`mix(a, b, t)`：按比例 `t` 混合两色；`lighten(c, t)`、`darken(c, t)` 分别与白、黑混合。'),
      DocItem('`luminance(c)`、`contrast(a, b)`：相对亮度与对比度。'),
      DocItem('`equals(a, b)`：两色是否相同。'),
      DocItem('`hsl(c)`、`fromHsl(h, s, l, a)`：与 HSL 互转。'),
    ], prefix: 'muselo.'),
    DocEvent('palette', '色板生成。', [
      DocItem('`build(spec)`：由 `{ primary, theme?, light[10], dark[10], grey[21] }` 生成完整色板，各级透明度自动派生。'),
      DocItem('`ramps(primary, { dark, end })`：由主色生成 `light`、`dark` 两个方向的 10 级色阶。'),
      DocItem('`greys(from, to)`：生成 21 级灰阶。'),
      DocItem('`recolor(base, primary, { dark })`：换主色，保留蓝本的端点与灰阶，适合给现成色板换色。'),
      DocItem('`steps`、`alphaSteps`、`greyKeys`：色阶、透明度与灰阶的键名常量。'),
    ], prefix: 'muselo.'),
    DocEvent('typography', '字体。', [
      DocItem('`build({ family, scale, sizes })`：`family` 可取 `system`、`serif`、`monospace`、`condensed` 或具体字体名；`scale` 范围 0.7～1.5；`sizes` 覆盖部分字号（pt）。'),
      DocItem('`fromOptions(o)`：读取 `typography()` 预设的 `fontFamily` 与 `textScale`。'),
      DocItem('`sizes`：默认字号阶梯 `display`、`title1`…`caption2`、`micro`；`families`：可选的字体族。'),
    ], prefix: 'muselo.'),
    DocEvent('buttons', '按钮样式。', [
      DocItem('`build({ shape, radius, fill, secondary, weight, background, foreground })`：'
          '`shape` 取 `capsule`（胶囊）、`rounded`（圆角，圆角大小为 `radius`，0～30 pt）或 `square`（方角）；'
          '`fill` 是主要按钮（确定、清除缓存等）的填充，取 `tinted`（主色浅底）、`solid`（主色实底）或 `outline`（主色描边）；'
          '`secondary` 是普通按钮（取消等）的填充，取 `glass`、`tinted` 或 `outline`；'
          '`weight` 是主要按钮的字重，取 `regular`、`medium`、`semibold` 或 `bold`；'
          '`background`、`foreground` 覆盖主要按钮的底色与文字色。'),
      DocItem('`fromOptions(o, extra)`：读取 `buttons()` 预设的 `buttonShape` 与 `buttonFill`，其余字段取 `extra`。'),
      DocItem('`shapes`、`fills`、`secondaryFills`、`weights`：可选值常量。'),
    ], prefix: 'muselo.'),
    DocEvent('shape / glass / motion / icons / controls / player', '形状、玻璃、动效、图标、控件与播放器。', [
      DocItem('`shape.build({ radius, spacing })`：`radius` 可写数字或 `square` / `standard` / `round`，`spacing` 可写数字或 `compact` / `regular` / `relaxed`。'),
      DocItem('`glass.build({ blur, density, sheen, stroke, shadow, flat })`；`glass.fromOptions(o)` 读取 `glassStyle`、`glassBlur`、`glassDensity`。'),
      DocItem('`motion.build({ scale })`、`icons.build({ style })`，各自的 `fromOptions(o, extra)` 读取 `motion()` 预设的键。'),
      DocItem('`controls.build({ chip, headerButtons, headerTiles })`、`player.build({ progress, lyricDim })`，各自的 `fromOptions(o, extra)` 读取 `controls()`、`player()` 预设的键；非法值回退默认。'),
      DocItem('`colorKeys`、`codeKeys`：`colors`、`code` 两段可用的键名常量。'),
    ], prefix: 'muselo.'),
    DocEvent('L', '`muselo.L(简体, 繁体, 英文)` 生成多语言文本，后两个可省略，省略时用简体。', [], prefix: 'muselo.'),
  ]),
  DocSection('import', '导入与更新', [
    DocList([
      DocItem('在「设置 › 外观 › 管理与导入主题」里，可以从链接、剪贴板（链接或脚本全文）或 `.js` 文件导入。'),
      DocItem('导入前会先执行一次 describe 和一次默认选项的 render，任何一步出错都会拒绝导入并显示错误信息。'),
      DocItem('从链接导入的主题可以「检查更新」：重新下载链接，内容有变化就替换脚本，用户设置保留。'),
      DocItem('主题的设置页面由选项自动生成，带实时预览和「恢复默认」。'),
    ]),
  ]),
  DocSection('tips', '编写建议', [
    DocList([
      DocItem('从一个内置主题改起最快：保留结构，换掉色值和选项。'),
      DocItem('`appearance: both` 的主题记得在 `render` 里按 `ctx.dark` 分别给出浅色和深色的底色与灰阶。'),
      DocItem('想让用户换色又不想重新调色阶时，用 `muselo.palette.recolor()`。'),
      DocItem('内容底板用带透明度的颜色（例如 `muselo.color.alpha(\'#ffffff\', 0.9)`）能透出壁纸，同时保证文字清晰。'),
      DocItem('改完后用同一个 `@id` 重新导入即可原地更新，已有设置不会丢。'),
    ]),
  ]),
];

const _example = r'''/**
 * @name 暮光
 * @name:zh-tw 暮光
 * @name:en-us Twilight
 * @id twilight
 * @version 1.0.0
 * @author 你的名字
 * @description 跟随系统深浅色，色调与底板可调
 * @description:en-us Follows light and dark mode, with adjustable tone
 */

// 可选的强调色
const TONES = {
  warm: '#e5484d',
  cool: '#3e63dd',
  forest: '#30a46c',
}

muselo.defineTheme({
  // both：浅色、深色两侧的主题列表里都会出现
  appearance: 'both',
  options: [
    {
      type: 'select',
      key: 'tone',
      section: 'color',
      label: muselo.L('色调', '色調', 'Tone'),
      default: 'warm',
      items: [
        { value: 'warm', label: muselo.L('暖红', '暖紅', 'Warm') },
        { value: 'cool', label: muselo.L('冷蓝', '冷藍', 'Cool') },
        { value: 'forest', label: muselo.L('森绿', '森綠', 'Forest') },
      ],
    },
    {
      type: 'switch',
      key: 'solid',
      section: 'background',
      label: muselo.L('不透明底板', '不透明底板', 'Solid Panels'),
      default: false,
    },
    muselo.options.background({ opacity: 0.9 }),
    muselo.options.typography(),
    muselo.options.buttons(),
  ],
  render(ctx) {
    const o = ctx.options
    const accent = TONES[o.tone]
    const palette = muselo.palette.build({
      primary: accent,
      ...muselo.palette.ramps(accent, { dark: ctx.dark }),
      grey: ctx.dark
        ? muselo.palette.greys('#121212', '#ffffff')
        : muselo.palette.greys('#ffffff', '#121212'),
    })
    const panel = ctx.dark ? '#1c1c1e' : '#ffffff'
    return {
      palette,
      background: {
        main: o.solid ? panel : muselo.color.alpha(panel, o.surfaceOpacity),
        image: o.wallpaperImage || null,
      },
      badges: {
        secondary: muselo.color.mix(accent, '#3b6cf0', 0.5),
      },
      typography: muselo.typography.fromOptions(o),
      buttons: muselo.buttons.fromOptions(o),
    }
  },
})''';

const _header = r'''/**
 * @name 晴空
 * @name:zh-tw 晴空
 * @name:en-us Clear Sky
 * @id clear_sky
 * @version 1.0.0
 * @author 你的名字
 * @description 浅色主题，蓝色强调
 * @homepage https://example.com
 */''';

const _defineSnippet = r'''muselo.defineTheme({
  appearance: 'light', // light | dark | both
  options: [
    muselo.options.accent('#2f7cf6'),
    muselo.options.background({ opacity: 0.92 }),
    muselo.options.typography(),
    muselo.options.buttons(),
  ],
  render(ctx) {
    const o = ctx.options
    return {
      palette: muselo.palette.build({
        primary: o.accent,
        ...muselo.palette.ramps(o.accent),
        grey: muselo.palette.greys('#ffffff', '#141414'),
      }),
      background: {
        main: muselo.color.alpha('#ffffff', o.surfaceOpacity),
        image: o.wallpaperImage || null,
      },
      typography: muselo.typography.fromOptions(o),
      buttons: muselo.buttons.fromOptions(o),
    }
  },
})''';

const _optionsSnippet = r'''options: [
  {
    type: 'slider',
    key: 'tint',
    section: 'color',
    label: muselo.L('染色强度', '染色強度', 'Tint'),
    description: muselo.L('底板混入多少强调色', '底板混入多少強調色', 'How much accent goes into panels'),
    min: 0,
    max: 0.3,
    step: 0.01,
    format: 'percent',
    default: 0.08,
  },
  {
    type: 'text',
    key: 'font',
    section: 'typography',
    label: muselo.L('字体名称', '字型名稱', 'Font Name'),
    placeholder: 'Noto Serif SC',
    maxLength: 40,
  },
]

// render 里读取：
const panel = muselo.color.mix('#ffffff', o.accent, o.tint)''';

const _paletteKeys = r'''c-primary                  // 主色
c-primary-alpha-100 … 900  // 主色的 9 级透明度
c-primary-light-100 … 1000 // 向浅色方向的 10 级，每级也带 -alpha-100 … 900
c-primary-dark-100 … 1000  // 向深色方向的 10 级，每级也带 -alpha-100 … 900
c-theme                    // 主题色块
c-000 … c-1000             // 21 级灰阶，步长 50
// 常用：c-850 正文色，c-450 次要文字，c-primary-light-1000 页面底色''';

const _colorKeys = r'''fill, separator, surface, surfaceStroke   // 填充、分隔线、磨砂卡片与描边
highlight, pressHighlight, controlTrack  // 按下高亮、玻璃按压高光、开关轨道
labelTertiary, labelDisabled             // 三级文字、禁用文字
destructive, destructiveText, success, warning  // 状态色（destructiveText 为红色小字，≥4.5:1）
providerTile, providerTileBorder         // 网盘品牌图标砖底色与描边
scrim, sheetScrim, drawerScrim           // 弹窗 / 面板 / 抽屉遮罩
shadow, artworkShadow                    // 玻璃与封面投影
artworkScrim, onArtwork                  // 封面上的暗化层与文字
toast, onToast                           // 提示条
searchField                              // 搜索框、输入框填充
favorite, listDefault, listLove, listTemp, chart   // 收藏与列表图标色
glassTint                                // 玻璃底色
lyricActive, lyricInactive               // 播放详情当前与其余歌词行
textShadow                               // 字体阴影开启时的文字阴影色''';
