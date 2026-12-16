// Muselo 主题运行时（API v1）。
//
// 每个主题脚本都在独立的 QuickJS 上下文里运行：先执行本文件，再执行主题脚本。
// 主题脚本调用 muselo.defineTheme({ appearance, options, render }) 声明自己，
// 宿主随后通过 __museloThemeHost.describe() 读取选项定义、通过 render(ctx) 取得主题数据。
// 运行环境是纯计算沙箱：没有网络、文件、定时器，也不能访问应用的其他状态。
'use strict'
;(function () {
  const API_VERSION = 1

  // 沙箱里没有控制台输出；提供空实现，免得脚本里的调试日志直接报错。
  if (typeof globalThis.console === 'undefined') {
    const noop = () => {}
    globalThis.console = Object.freeze({ log: noop, info: noop, warn: noop, error: noop, debug: noop })
  }

  // ---------------------------------------------------------------- color

  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v))
  const round2 = v => Math.round(v * 100) / 100

  function hslToRgb(h, s, l) {
    h = ((h % 360) + 360) % 360 / 360
    if (s === 0) return [l * 255, l * 255, l * 255]
    const q = l < 0.5 ? l * (1 + s) : l + s - l * s
    const p = 2 * l - q
    const f = t => {
      if (t < 0) t += 1
      if (t > 1) t -= 1
      if (t < 1 / 6) return p + (q - p) * 6 * t
      if (t < 1 / 2) return q
      if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6
      return p
    }
    return [f(h + 1 / 3) * 255, f(h) * 255, f(h - 1 / 3) * 255]
  }

  function rgbToHsl({ r, g, b }) {
    r /= 255
    g /= 255
    b /= 255
    const max = Math.max(r, g, b)
    const min = Math.min(r, g, b)
    const l = (max + min) / 2
    if (max === min) return { h: 0, s: 0, l }
    const d = max - min
    const s = l > 0.5 ? d / (2 - max - min) : d / (max + min)
    let h
    if (max === r) h = (g - b) / d + (g < b ? 6 : 0)
    else if (max === g) h = (b - r) / d + 2
    else h = (r - g) / d + 4
    return { h: h * 60, s, l }
  }

  /** 解析 #rgb、#rgba、#rrggbb、#rrggbbaa、rgb()/rgba()、hsl()/hsla()，或 {r,g,b,a} 对象。 */
  function parse(input) {
    if (input && typeof input === 'object' && 'r' in input) {
      return { r: +input.r, g: +input.g, b: +input.b, a: input.a == null ? 1 : +input.a }
    }
    const s = String(input == null ? '' : input).trim().toLowerCase()
    let m = /^#([0-9a-f]{3,8})$/.exec(s)
    if (m) {
      let hex = m[1]
      if (hex.length === 3 || hex.length === 4) hex = hex.split('').map(c => c + c).join('')
      if (hex.length === 6 || hex.length === 8) {
        const n = i => parseInt(hex.slice(i, i + 2), 16)
        return { r: n(0), g: n(2), b: n(4), a: hex.length === 8 ? round2(n(6) / 255) : 1 }
      }
    }
    m = /^(rgba?|hsla?)\(([^)]*)\)$/.exec(s)
    if (m) {
      const parts = m[2].split(/[\s,/]+/).filter(Boolean)
      const num = (v, scale) => (v.endsWith('%') ? (parseFloat(v) / 100) * scale : parseFloat(v))
      if (parts.length >= 3 && parts.every(p => !isNaN(parseFloat(p)))) {
        const a = parts.length > 3 ? clamp(num(parts[3], 1), 0, 1) : 1
        if (m[1].startsWith('rgb')) {
          return { r: clamp(num(parts[0], 255), 0, 255), g: clamp(num(parts[1], 255), 0, 255), b: clamp(num(parts[2], 255), 0, 255), a }
        }
        const [r, g, b] = hslToRgb(parseFloat(parts[0]), clamp(num(parts[1], 1), 0, 1), clamp(num(parts[2], 1), 0, 1))
        return { r, g, b, a }
      }
    }
    throw new TypeError('Invalid color: ' + input)
  }

  function isColor(input) {
    try {
      parse(input)
      return true
    } catch (_) {
      return false
    }
  }

  const fmtNum = v => (Number.isInteger(v) ? String(v) : String(round2(v)))

  /** 输出宿主认识的 CSS 颜色字符串：不透明为 rgb()，否则 rgba()。 */
  function format(color) {
    const c = parse(color)
    const rgb = `${fmtNum(c.r)}, ${fmtNum(c.g)}, ${fmtNum(c.b)}`
    return c.a >= 1 ? `rgb(${rgb})` : `rgba(${rgb}, ${fmtNum(c.a)})`
  }

  function toHex(color) {
    const c = parse(color)
    const h = v => Math.round(clamp(v, 0, 255)).toString(16).padStart(2, '0')
    return '#' + h(c.r) + h(c.g) + h(c.b) + (c.a < 1 ? h(c.a * 255) : '')
  }

  const roundRgb = c => ({ r: Math.round(c.r), g: Math.round(c.g), b: Math.round(c.b), a: c.a })

  /** 设置不透明度（0~1）。 */
  const alpha = (color, a) => format({ ...parse(color), a: clamp(a, 0, 1) })

  /** 从 a 向 b 线性混合，t=0 为 a，t=1 为 b。 */
  function mix(a, b, t) {
    const x = parse(a)
    const y = parse(b)
    const k = clamp(t, 0, 1)
    return format({ r: x.r + (y.r - x.r) * k, g: x.g + (y.g - x.g) * k, b: x.b + (y.b - x.b) * k, a: x.a + (y.a - x.a) * k })
  }

  const lighten = (color, t) => mix(color, '#ffffff', t)
  const darken = (color, t) => mix(color, '#000000', t)

  function luminance(color) {
    const c = parse(color)
    const ch = v => {
      v /= 255
      return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b)
  }

  function contrast(a, b) {
    const x = luminance(a)
    const y = luminance(b)
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
  }

  function equals(a, b) {
    try {
      const x = roundRgb(parse(a))
      const y = roundRgb(parse(b))
      return x.r === y.r && x.g === y.g && x.b === y.b && Math.abs(x.a - y.a) < 0.005
    } catch (_) {
      return false
    }
  }

  const hsl = color => {
    const c = parse(color)
    return { ...rgbToHsl(c), a: c.a }
  }
  const fromHsl = (h, s, l, a = 1) => {
    const [r, g, b] = hslToRgb(h, clamp(s, 0, 1), clamp(l, 0, 1))
    return format(roundRgb({ r, g, b, a }))
  }

  const color = Object.freeze({ parse, isColor, format, toHex, alpha, mix, lighten, darken, luminance, contrast, equals, hsl, fromHsl })

  // ---------------------------------------------------------------- palette

  // 宿主界面读取的色板键：c-primary 及其 10 级浅色、10 级深色和各自 9 级透明度，
  // c-theme（主题色块）与 21 级灰阶 c-000…c-1000。
  const STEPS = [100, 200, 300, 400, 500, 600, 700, 800, 900, 1000]
  const ALPHA_STEPS = [100, 200, 300, 400, 500, 600, 700, 800, 900]
  const GREY_KEYS = ['000', '050', '100', '150', '200', '250', '300', '350', '400', '450', '500', '550', '600', '650', '700', '750', '800', '850', '900', '950', '1000']

  const alphaStep = (c, step) => {
    const x = parse(c)
    return `rgba(${fmtNum(x.r)}, ${fmtNum(x.g)}, ${fmtNum(x.b)}, ${(x.a * (1000 - step) / 1000).toFixed(2)})`
  }

  function list(values, n, name) {
    if (!Array.isArray(values) || values.length !== n) throw new TypeError(`palette.${name} must have ${n} colors`)
    return values.map(format)
  }

  /**
   * 由基础色阶构建完整色板。
   * spec: { primary, theme?, light: 10 色, dark: 10 色, grey: 21 色 }
   * 「light」「dark」是相对主色的两个方向（深色主题里 light 方向反而更暗），每级自动派生 9 级透明度。
   */
  function build(spec) {
    const out = {}
    const primary = format(spec.primary)
    out['c-primary'] = primary
    for (const s of ALPHA_STEPS) out[`c-primary-alpha-${s}`] = alphaStep(primary, s)
    for (const [name, values] of [['light', spec.light], ['dark', spec.dark]]) {
      list(values, 10, name).forEach((c, i) => {
        out[`c-primary-${name}-${STEPS[i]}`] = c
        for (const s of ALPHA_STEPS) out[`c-primary-${name}-${STEPS[i]}-alpha-${s}`] = alphaStep(c, s)
      })
    }
    out['c-theme'] = format(spec.theme == null ? primary : spec.theme)
    list(spec.grey, 21, 'grey').forEach((c, i) => {
      out[`c-${GREY_KEYS[i]}`] = c
    })
    return out
  }

  function iterate(from, target, keep, n) {
    let c = parse(from)
    const t = parse(target)
    const out = []
    for (let i = 0; i < n; i++) {
      c = roundRgb({ r: c.r + (t.r - c.r) * (1 - keep), g: c.g + (t.g - c.g) * (1 - keep), b: c.b + (t.b - c.b) * (1 - keep), a: c.a })
      out.push(format(c))
    }
    return out
  }

  /**
   * 由一个主色生成两个方向的色阶。
   * 浅色主题：light 每级向白色靠 20%，第 10 级为 end（默认白）；dark 每级乘 0.9 向黑色靠。
   * 深色主题：dark 每级向白色靠 20%；light 每级向黑色靠 10%，第 10 级为 end（应用底色）。
   */
  function ramps(primary, { dark = false, end } = {}) {
    if (!dark) {
      return {
        light: [...iterate(primary, '#ffffff', 0.8, 9), format(end == null ? '#ffffff' : end)],
        dark: iterate(primary, '#000000', 0.9, 10),
      }
    }
    return {
      light: [...iterate(primary, '#000000', 0.9, 9), format(end == null ? '#121212' : end)],
      dark: iterate(primary, '#ffffff', 0.8, 10),
    }
  }

  /** 21 级灰阶：从 from（c-000）线性过渡到 to（c-1000）。 */
  function greys(from, to) {
    return GREY_KEYS.map((_, i) => format(roundRgb(parse(mix(from, to, i / 20)))))
  }

  /**
   * 以 base 为蓝本换一个主色：重新生成两个方向的色阶（沿用 base 的端点与灰阶）；
   * base.theme 原本等于主色时随之更换。
   */
  function recolor(base, primary, { dark = false } = {}) {
    const r = ramps(primary, { dark, end: base.light[9] })
    return {
      primary,
      theme: base.theme == null || equals(base.theme, base.primary) ? primary : base.theme,
      light: r.light,
      dark: r.dark,
      grey: base.grey,
    }
  }

  const palette = Object.freeze({ build, ramps, greys, recolor, steps: STEPS, alphaSteps: ALPHA_STEPS, greyKeys: GREY_KEYS })

  // ---------------------------------------------------------------- typography

  const SIZES = Object.freeze({ display: 34, title1: 28, title2: 22, title3: 20, heading: 18, body: 17, callout: 16, subhead: 15, text: 14, label: 13, caption: 12, caption2: 11, micro: 10 })
  const FAMILIES = ['system', 'serif', 'monospace', 'condensed']

  /** 字体设置：family 为系统字体族（system/serif/monospace/condensed 或具体字体名），scale 为整体文字缩放，sizes 覆盖字号阶梯（pt）。 */
  function typographyBuild({ family = 'system', scale = 1, sizes = {} } = {}) {
    const out = { ...SIZES }
    for (const k of Object.keys(sizes || {})) {
      if (k in SIZES && typeof sizes[k] === 'number' && isFinite(sizes[k])) out[k] = clamp(sizes[k], 6, 80)
    }
    return { family: String(family || 'system'), scale: clamp(+scale || 1, 0.7, 1.5), sizes: out }
  }

  const typography = Object.freeze({
    sizes: SIZES,
    families: FAMILIES,
    build: typographyBuild,
    fromOptions: (o, extra = {}) => typographyBuild({ ...extra, family: o.fontFamily, scale: o.textScale }),
  })

  // ---------------------------------------------------------------- buttons

  const BUTTON_SHAPES = ['capsule', 'rounded', 'square']
  const BUTTON_FILLS = ['tinted', 'solid', 'outline']
  const BUTTON_SECONDARY_FILLS = ['glass', 'tinted', 'outline']
  const BUTTON_WEIGHTS = ['regular', 'medium', 'semibold', 'bold']

  /**
   * 按钮样式：shape 为形状（capsule 胶囊 / rounded 圆角 / square 方角），radius 为 rounded 的圆角（pt）；
   * fill 为主要按钮的填充（tinted 主色浅底 / solid 主色实底 / outline 主色描边），
   * secondary 为普通按钮的填充（glass 玻璃 / tinted 浅底 / outline 描边），weight 为主要按钮文字字重；
   * background、foreground 可覆盖主要按钮的底色与文字色。
   */
  function buttonsBuild({ shape = 'capsule', radius = 10, fill = 'tinted', secondary = 'glass', weight = 'semibold', background, foreground } = {}) {
    const pick = (v, list, def) => (list.includes(v) ? v : def)
    return {
      shape: pick(shape, BUTTON_SHAPES, 'capsule'),
      radius: clamp(typeof radius === 'number' && isFinite(radius) ? radius : 10, 0, 30),
      fill: pick(fill, BUTTON_FILLS, 'tinted'),
      secondary: pick(secondary, BUTTON_SECONDARY_FILLS, 'glass'),
      weight: pick(weight, BUTTON_WEIGHTS, 'semibold'),
      background: background == null || background === '' ? null : format(background),
      foreground: foreground == null || foreground === '' ? null : format(foreground),
    }
  }

  const buttons = Object.freeze({
    shapes: BUTTON_SHAPES,
    fills: BUTTON_FILLS,
    secondaryFills: BUTTON_SECONDARY_FILLS,
    weights: BUTTON_WEIGHTS,
    build: buttonsBuild,
    fromOptions: (o, extra = {}) => buttonsBuild({ ...extra, shape: o.buttonShape, fill: o.buttonFill }),
  })

  // ---------------------------------------------------------------- semantic colors

  // 界面语义色：不给的键由宿主按色板与深浅色推导（与未接管前的外观一致）。
  const COLOR_KEYS = Object.freeze([
    'fill', 'separator', 'surface', 'surfaceStroke', 'highlight', 'controlTrack', 'pressHighlight',
    'labelTertiary', 'labelDisabled', 'destructive', 'success', 'warning',
    'scrim', 'sheetScrim', 'drawerScrim', 'shadow', 'artworkShadow', 'artworkScrim', 'onArtwork',
    'toast', 'onToast', 'searchField', 'favorite', 'listDefault', 'listLove', 'listTemp', 'chart', 'glassTint',
    'lyricActive', 'lyricInactive', 'textShadow',
  ])

  // 代码查看器配色（文档、主题脚本代码）。
  const CODE_KEYS = Object.freeze([
    'surface', 'header', 'border', 'gutter', 'gutterBg', 'plain', 'comment', 'docTag',
    'keyword', 'constant', 'string', 'number', 'func', 'prop',
  ])

  function pickColors(src, keys) {
    const out = {}
    if (!src || typeof src !== 'object') return out
    for (const k of keys) if (src[k] != null && src[k] !== '' && isColor(src[k])) out[k] = format(src[k])
    return out
  }

  // ---------------------------------------------------------------- shape

  const RADIUS_PRESETS = Object.freeze({ square: 0.35, standard: 1, round: 1.4 })
  const SPACING_PRESETS = Object.freeze({ compact: 0.85, regular: 1, relaxed: 1.15 })
  const num = (v, def, lo, hi) => clamp(typeof v === 'number' && isFinite(v) ? v : def, lo, hi)

  /**
   * 形状与间距：radius 为全局圆角系数（0 方角 ~ 2 更圆，也可写 square/standard/round），
   * spacing 为间距密度（0.75 ~ 1.35，也可写 compact/regular/relaxed）。
   */
  function shapeBuild({ radius = 1, spacing = 1 } = {}) {
    const r = typeof radius === 'string' ? RADIUS_PRESETS[radius] : radius
    const sp = typeof spacing === 'string' ? SPACING_PRESETS[spacing] : spacing
    return { radius: num(r, 1, 0, 2), spacing: num(sp, 1, 0.75, 1.35) }
  }

  const shape = Object.freeze({
    radiusPresets: RADIUS_PRESETS,
    spacingPresets: SPACING_PRESETS,
    build: shapeBuild,
    fromOptions: (o, extra = {}) => shapeBuild({ ...extra, radius: o.cornerRadius, spacing: o.spacing }),
  })

  // ---------------------------------------------------------------- glass

  /**
   * 玻璃材质：blur 背景模糊半径（0 ~ 40），density 着色浓度调整（-1 更通透 ~ 1 更不透明），
   * sheen 顶部光泽、stroke 渐变描边、shadow 浮动投影的开关；flat 为 true 时改为不透明的扁平面板（不模糊）。
   */
  function glassBuild({ blur = 16, density = 0, sheen = true, stroke = true, shadow = true, flat = false } = {}) {
    return { blur: num(blur, 16, 0, 40), density: num(density, 0, -1, 1), sheen: sheen !== false, stroke: stroke !== false, shadow: shadow !== false, flat: flat === true }
  }

  const glass = Object.freeze({
    build: glassBuild,
    fromOptions: (o, extra = {}) =>
      glassBuild({ ...extra, blur: o.glassBlur, density: o.glassDensity, flat: o.glassStyle === 'flat', sheen: o.glassStyle !== 'plain' && o.glassStyle !== 'flat' }),
  })

  // ---------------------------------------------------------------- motion & icons

  /** 动效：scale 为全局时长系数（0 关闭动画 ~ 2 更舒缓）。 */
  const motionBuild = ({ scale = 1 } = {}) => ({ scale: num(scale, 1, 0, 2) })
  const motion = Object.freeze({ build: motionBuild, fromOptions: (o, extra = {}) => motionBuild({ ...extra, scale: o.motionScale == null ? extra.scale : +o.motionScale }) })

  const ICON_STYLES = Object.freeze(['default', 'outline', 'fill'])
  /** 图标风格：default 播放控制实心、其余线性；outline 全部线性；fill 全部实心。 */
  const iconsBuild = ({ style = 'default' } = {}) => ({ style: ICON_STYLES.includes(style) ? style : 'default' })
  const icons = Object.freeze({ styles: ICON_STYLES, build: iconsBuild, fromOptions: (o, extra = {}) => iconsBuild({ ...extra, style: o.iconStyle }) })

  /** 桌面歌词「跟随主题」时使用的颜色：played 已播放、unplayed 未播放、shadow 描影；不给时宿主用强调色（已播放）、白色（未播放）与半透明黑（描影）。 */
  const lyricBuild = (src = {}) => pickColors(src, ['played', 'unplayed', 'shadow'])

  // ---------------------------------------------------------------- controls & player

  const CHIP_STYLES = Object.freeze(['tinted', 'solid', 'outline'])
  const HEADER_BUTTON_STYLES = Object.freeze(['glass', 'plain'])
  const PROGRESS_STYLES = Object.freeze(['ios', 'classic'])
  const oneOf = (list, v, def) => (list.includes(v) ? v : def)

  /**
   * 控件：chip 为分类 / 平台筛选标签的选中样式（tinted 主色淡底、solid 主色实底、outline 主色描边），
   * headerButtons 为页面顶栏右侧按钮（glass 玻璃圆钮、plain 纯主色图标），headerTiles 为列表标题前是否显示彩色图标块。
   */
  const controlsBuild = ({ chip = 'tinted', headerButtons = 'glass', headerTiles = false } = {}) => ({
    chip: oneOf(CHIP_STYLES, chip, 'tinted'),
    headerButtons: oneOf(HEADER_BUTTON_STYLES, headerButtons, 'glass'),
    headerTiles: headerTiles === true,
  })
  const controls = Object.freeze({
    chipStyles: CHIP_STYLES,
    headerButtonStyles: HEADER_BUTTON_STYLES,
    build: controlsBuild,
    fromOptions: (o, extra = {}) =>
      controlsBuild({ ...extra, chip: o.chipStyle ?? extra.chip, headerButtons: o.headerButtons ?? extra.headerButtons, headerTiles: o.headerTiles ?? extra.headerTiles }),
  })

  /** 播放详情：progress 为进度条样式（ios 细条、classic 带圆点），lyricDim 为非当前歌词行的不透明度（0.2 ~ 1）。 */
  const playerBuild = ({ progress = 'ios', lyricDim = 0.6 } = {}) => ({
    progress: oneOf(PROGRESS_STYLES, progress, 'ios'),
    lyricDim: num(lyricDim, 0.6, 0.2, 1),
  })
  const player = Object.freeze({
    progressStyles: PROGRESS_STYLES,
    build: playerBuild,
    fromOptions: (o, extra = {}) => playerBuild({ ...extra, progress: o.progressStyle ?? extra.progress, lyricDim: o.lyricDim ?? extra.lyricDim }),
  })

  // ---------------------------------------------------------------- options

  /** 多语言文本：{'zh-cn', 'zh-tw', 'en-us'}，宿主按当前语言取值，缺失时回退到 zh-cn / en-us。 */
  const L = (zhCN, zhTW, enUS) => ({ 'zh-cn': zhCN, 'zh-tw': zhTW == null ? zhCN : zhTW, 'en-us': enUS == null ? zhCN : enUS })

  const options = Object.freeze({
    accent: def => ({
      type: 'color',
      key: 'accent',
      section: 'color',
      label: L('强调色', '強調色', 'Accent Color'),
      description: L('按钮、进度条、选中态等使用的主色', '按鈕、進度條、選取狀態等使用的主色', 'Used by buttons, progress and selection'),
      default: def,
    }),
    typography: () => [
      {
        type: 'select',
        key: 'fontFamily',
        section: 'typography',
        label: L('字体', '字體', 'Font'),
        default: 'system',
        items: [
          { value: 'system', label: L('系统默认', '系統預設', 'System') },
          { value: 'serif', label: L('衬线体', '襯線體', 'Serif') },
          { value: 'monospace', label: L('等宽体', '等寬體', 'Monospace') },
          { value: 'condensed', label: L('窄体', '窄體', 'Condensed') },
        ],
      },
      {
        type: 'slider',
        key: 'textScale',
        section: 'typography',
        label: L('文字大小', '文字大小', 'Text Size'),
        default: 1,
        min: 0.85,
        max: 1.25,
        step: 0.05,
        format: 'percent',
      },
    ],
    /** 按钮：形状与主要按钮的填充方式，配合 muselo.buttons.fromOptions() 使用。 */
    buttons: ({ shape = 'capsule', fill = 'tinted' } = {}) => [
      {
        type: 'select',
        key: 'buttonShape',
        section: 'buttons',
        label: L('按钮形状', '按鈕形狀', 'Button Shape'),
        default: shape,
        items: [
          { value: 'capsule', label: L('胶囊', '膠囊', 'Capsule') },
          { value: 'rounded', label: L('圆角', '圓角', 'Rounded') },
          { value: 'square', label: L('方角', '方角', 'Square') },
        ],
      },
      {
        type: 'select',
        key: 'buttonFill',
        section: 'buttons',
        label: L('主要按钮样式', '主要按鈕樣式', 'Primary Button Style'),
        description: L('确定、清除缓存等主要操作按钮的填充方式', '確定、清除快取等主要操作按鈕的填充方式', 'How confirm, clear cache and other primary buttons are filled'),
        default: fill,
        items: [
          { value: 'tinted', label: L('浅色底', '淺色底', 'Tinted') },
          { value: 'solid', label: L('实色底', '實色底', 'Solid') },
          { value: 'outline', label: L('描边', '描邊', 'Outline') },
        ],
      },
    ],
    /** 形状：圆角系数与间距密度。 */
    shape: ({ radius = 1, spacing = 1 } = {}) => [
      {
        type: 'slider',
        key: 'cornerRadius',
        section: 'shape',
        label: L('圆角', '圓角', 'Corner Radius'),
        description: L('0 为方角，越大越圆', '0 為方角，越大越圓', '0 is square; higher is rounder'),
        default: radius,
        min: 0,
        max: 2,
        step: 0.05,
        format: 'percent',
      },
      {
        type: 'select',
        key: 'spacing',
        section: 'shape',
        label: L('间距', '間距', 'Spacing'),
        default: spacing === 1 ? 'regular' : spacing,
        items: [
          { value: 'compact', label: L('紧凑', '緊湊', 'Compact') },
          { value: 'regular', label: L('标准', '標準', 'Regular') },
          { value: 'relaxed', label: L('宽松', '寬鬆', 'Relaxed') },
        ],
      },
    ],
    /** 玻璃材质：样式、模糊与浓度。 */
    glass: ({ style = 'glass', blur = 16, density = 0 } = {}) => [
      {
        type: 'select',
        key: 'glassStyle',
        section: 'glass',
        label: L('材质', '材質', 'Material'),
        default: style,
        items: [
          { value: 'glass', label: L('液态玻璃', '液態玻璃', 'Liquid Glass') },
          { value: 'plain', label: L('磨砂（无光泽）', '磨砂（無光澤）', 'Frosted (No Sheen)') },
          { value: 'flat', label: L('扁平不透明', '扁平不透明', 'Flat Opaque') },
        ],
      },
      { type: 'slider', key: 'glassBlur', section: 'glass', label: L('模糊程度', '模糊程度', 'Blur'), default: blur, min: 0, max: 40, step: 1 },
      {
        type: 'slider',
        key: 'glassDensity',
        section: 'glass',
        label: L('着色浓度', '著色濃度', 'Tint Density'),
        description: L('负值更通透，正值更不透明', '負值更通透，正值更不透明', 'Lower is clearer, higher is more opaque'),
        default: density,
        min: -1,
        max: 1,
        step: 0.05,
      },
    ],
    /** 动效速度与图标风格。 */
    motion: ({ scale = 1, iconStyle = 'default' } = {}) => [
      {
        type: 'select',
        key: 'motionScale',
        section: 'motion',
        label: L('动画', '動畫', 'Animations'),
        default: String(scale),
        items: [
          { value: '0', label: L('关闭', '關閉', 'Off') },
          { value: '0.7', label: L('较快', '較快', 'Faster') },
          { value: '1', label: L('标准', '標準', 'Standard') },
          { value: '1.4', label: L('舒缓', '舒緩', 'Relaxed') },
        ],
      },
      {
        type: 'select',
        key: 'iconStyle',
        section: 'motion',
        label: L('图标风格', '圖示風格', 'Icon Style'),
        default: iconStyle,
        items: [
          { value: 'default', label: L('默认', '預設', 'Default') },
          { value: 'outline', label: L('线性', '線性', 'Outline') },
          { value: 'fill', label: L('实心', '實心', 'Filled') },
        ],
      },
    ],
    /** 控件样式：筛选标签、顶栏按钮与列表图标块。 */
    controls: ({ chip = 'tinted', headerButtons = 'glass', headerTiles = false } = {}) => [
      {
        type: 'select',
        key: 'chipStyle',
        section: 'controls',
        label: L('筛选标签', '篩選標籤', 'Filter Chips'),
        description: L('分类、平台等标签选中时的样式', '分類、平台等標籤選取時的樣式', 'How selected category and source chips look'),
        default: chip,
        items: [
          { value: 'tinted', label: L('淡色', '淡色', 'Tinted') },
          { value: 'solid', label: L('实色', '實色', 'Filled') },
          { value: 'outline', label: L('描边', '描邊', 'Outline') },
        ],
      },
      {
        type: 'select',
        key: 'headerButtons',
        section: 'controls',
        label: L('顶栏按钮', '頂欄按鈕', 'Header Buttons'),
        default: headerButtons,
        items: [
          { value: 'glass', label: L('玻璃圆钮', '玻璃圓鈕', 'Glass Circles') },
          { value: 'plain', label: L('纯图标', '純圖示', 'Plain Icons') },
        ],
      },
      { type: 'switch', key: 'headerTiles', section: 'controls', label: L('标题图标块', '標題圖示塊', 'Title Icon Tiles'), description: L('在「我的列表」「排行榜」标题前显示彩色图标', '在「我的列表」「排行榜」標題前顯示彩色圖示', 'Show a colored icon before list and chart titles'), default: headerTiles },
    ],
    /** 播放详情：进度条样式与非当前歌词的透明度。 */
    player: ({ progress = 'ios', lyricDim = 0.6 } = {}) => [
      {
        type: 'select',
        key: 'progressStyle',
        section: 'player',
        label: L('进度条', '進度條', 'Progress Bar'),
        default: progress,
        items: [
          { value: 'ios', label: L('细条（iOS）', '細條（iOS）', 'Slim (iOS)') },
          { value: 'classic', label: L('经典圆点', '經典圓點', 'Classic Knob') },
        ],
      },
      { type: 'slider', key: 'lyricDim', section: 'player', label: L('其余歌词亮度', '其餘歌詞亮度', 'Other Lyric Lines'), default: lyricDim, min: 0.2, max: 1, step: 0.05, format: 'percent' },
    ],
    /** 背景：自定义壁纸（任何主题都可用）、自带壁纸开关（仅有壁纸的主题）与内容底板不透明度。 */
    background: ({ wallpaper = false, opacity = 1 } = {}) => [
      ...(wallpaper
        ? [{ type: 'switch', key: 'wallpaper', section: 'background', label: L('显示主题壁纸', '顯示主題桌布', 'Show Theme Wallpaper'), default: true }]
        : []),
      {
        type: 'image',
        key: 'wallpaperImage',
        section: 'background',
        label: L('自定义壁纸', '自訂桌布', 'Custom Wallpaper'),
        description: L('选择后替代主题自带的背景', '選擇後取代主題內建的背景', 'Replaces the theme background'),
        default: '',
      },
      {
        type: 'slider',
        key: 'surfaceOpacity',
        section: 'background',
        label: L('内容底板不透明度', '內容底板不透明度', 'Panel Opacity'),
        default: opacity,
        min: 0,
        max: 1,
        step: 0.05,
        format: 'percent',
      },
    ],
  })

  // ---------------------------------------------------------------- definition

  let definition = null

  const OPTION_TYPES = ['color', 'switch', 'select', 'slider', 'text', 'image']

  function normalizeOption(o, i) {
    if (!o || typeof o !== 'object') throw new TypeError(`options[${i}] must be an object`)
    const key = String(o.key || '')
    if (!/^[A-Za-z_][\w-]{0,63}$/.test(key)) throw new TypeError(`options[${i}].key is invalid`)
    if (!OPTION_TYPES.includes(o.type)) throw new TypeError(`options[${i}].type must be one of ${OPTION_TYPES.join('/')}`)
    const out = { type: o.type, key, label: o.label == null ? key : o.label }
    if (o.description != null) out.description = o.description
    if (o.section != null) out.section = o.section
    switch (o.type) {
      case 'color':
        out.default = format(o.default == null ? '#000000' : o.default)
        break
      case 'switch':
        out.default = !!o.default
        break
      case 'select': {
        const items = Array.isArray(o.items) ? o.items : []
        if (!items.length) throw new TypeError(`options[${i}].items is empty`)
        out.items = items.map(it => (typeof it === 'object' && it ? { value: String(it.value), label: it.label == null ? String(it.value) : it.label } : { value: String(it), label: String(it) }))
        out.default = out.items.some(it => it.value === String(o.default)) ? String(o.default) : out.items[0].value
        break
      }
      case 'slider': {
        const min = +o.min || 0
        const max = o.max == null ? 1 : +o.max
        if (!(max > min)) throw new TypeError(`options[${i}] max must be greater than min`)
        out.min = min
        out.max = max
        if (o.step != null && +o.step > 0) out.step = +o.step
        if (o.format != null) out.format = String(o.format)
        out.default = clamp(o.default == null ? min : +o.default, min, max)
        break
      }
      case 'text':
        out.default = o.default == null ? '' : String(o.default)
        if (o.placeholder != null) out.placeholder = o.placeholder
        if (o.maxLength != null) out.maxLength = +o.maxLength
        break
      case 'image':
        out.default = o.default == null ? '' : String(o.default)
        break
    }
    return out
  }

  function defineTheme(def) {
    if (definition) throw new Error('defineTheme can only be called once')
    if (!def || typeof def.render !== 'function') throw new TypeError('defineTheme requires a render(ctx) function')
    const appearance = def.appearance == null ? 'light' : String(def.appearance)
    if (!['light', 'dark', 'both'].includes(appearance)) throw new TypeError('appearance must be light, dark or both')
    const opts = (Array.isArray(def.options) ? def.options : []).flat().map(normalizeOption)
    const seen = new Set()
    for (const o of opts) {
      if (seen.has(o.key)) throw new TypeError(`Duplicate option key: ${o.key}`)
      seen.add(o.key)
    }
    definition = { appearance, options: opts, render: def.render }
  }

  /** 把用户值校正为合法值；非法或缺失时用默认值。 */
  function resolveOptions(values) {
    const out = {}
    const v = values && typeof values === 'object' ? values : {}
    for (const o of definition.options) {
      const x = v[o.key]
      switch (o.type) {
        case 'color':
          out[o.key] = isColor(x) ? format(x) : o.default
          break
        case 'switch':
          out[o.key] = typeof x === 'boolean' ? x : o.default
          break
        case 'select':
          out[o.key] = o.items.some(it => it.value === x) ? x : o.default
          break
        case 'slider':
          out[o.key] = typeof x === 'number' && isFinite(x) ? clamp(x, o.min, o.max) : o.default
          break
        default:
          out[o.key] = typeof x === 'string' ? x : o.default
      }
    }
    return Object.freeze(out)
  }

  const obj = v => (v && typeof v === 'object' ? v : {})

  function normalizeOutput(out, dark) {
    if (!out || typeof out !== 'object') throw new TypeError('render must return an object')
    const isDark = out.dark == null ? dark : !!out.dark
    const pal = {}
    const src = out.palette && typeof out.palette === 'object' ? out.palette : null
    if (!src || src['c-primary'] == null) throw new TypeError('render result needs palette["c-primary"]')
    // 缺少的色板键由主色补齐，脚本只给主色也能得到完整色板。
    const primary = format(src['c-primary'])
    const filled = build({ primary, ...ramps(primary, { dark: isDark }), grey: isDark ? greys('#121212', '#ffffff') : greys('#ffffff', '#121212') })
    for (const k of Object.keys(filled)) pal[k] = src[k] == null ? filled[k] : format(src[k])
    const bg = out.background && typeof out.background === 'object' ? out.background : {}
    const badges = out.badges && typeof out.badges === 'object' ? out.badges : {}
    const image = bg.image == null || bg.image === '' ? null : String(bg.image)
    return {
      apiVersion: API_VERSION,
      dark: isDark,
      swatch: format(out.swatch == null ? pal['c-theme'] : out.swatch),
      palette: pal,
      background: {
        app: format(bg.app == null ? pal['c-primary-light-600-alpha-700'] : bg.app),
        main: format(bg.main == null ? (isDark ? 'rgba(19, 19, 19, 0.95)' : '#ffffff') : bg.main),
        image,
        position: bg.position == null ? 'center' : String(bg.position),
        size: bg.size == null ? 'cover' : String(bg.size),
      },
      badges: {
        primary: format(badges.primary == null ? pal['c-primary'] : badges.primary),
        secondary: format(badges.secondary == null ? pal['c-primary'] : badges.secondary),
        tertiary: format(badges.tertiary == null ? pal['c-primary'] : badges.tertiary),
      },
      typography: typographyBuild(out.typography || {}),
      buttons: buttonsBuild(out.buttons && typeof out.buttons === 'object' ? out.buttons : {}),
      colors: pickColors(out.colors, COLOR_KEYS),
      code: pickColors(out.code, CODE_KEYS),
      shape: shapeBuild(obj(out.shape)),
      glass: glassBuild(obj(out.glass)),
      motion: motionBuild(obj(out.motion)),
      icons: iconsBuild(obj(out.icons)),
      lyric: lyricBuild(obj(out.lyric)),
      controls: controlsBuild(obj(out.controls)),
      player: playerBuild(obj(out.player)),
    }
  }

  const host = Object.freeze({
    describe() {
      if (!definition) throw new Error('The script did not call muselo.defineTheme()')
      return JSON.stringify({ apiVersion: API_VERSION, appearance: definition.appearance, options: definition.options })
    },
    render(ctxJson) {
      if (!definition) throw new Error('The script did not call muselo.defineTheme()')
      const raw = JSON.parse(ctxJson)
      const dark = definition.appearance === 'both' ? !!raw.dark : definition.appearance === 'dark'
      const ctx = Object.freeze({
        dark,
        options: resolveOptions(raw.options),
        platform: String(raw.platform || ''),
        locale: String(raw.locale || ''),
        apiVersion: API_VERSION,
      })
      return JSON.stringify(normalizeOutput(definition.render(ctx), dark))
    },
  })

  Object.defineProperty(globalThis, '__museloThemeHost', { value: host })
  Object.defineProperty(globalThis, 'muselo', {
    value: Object.freeze({ apiVersion: API_VERSION, defineTheme, color, palette, typography, buttons, shape, glass, motion, icons, controls, player, options, L, colorKeys: COLOR_KEYS, codeKeys: CODE_KEYS }),
  })
})()
