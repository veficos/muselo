/**
 * @name 淡雅深蓝
 * @name:zh-tw 淡雅深藍
 * @name:en-us Blue Plus
 * @id blue_plus
 * @version 1.2.0
 * @author Muselo
 * @description 纯色浅色主题
 * @description:zh-tw 純色淺色主題
 * @description:en-us Solid light theme
 */

// 中性灰阶带一点主色的色相（深端色度约 1%，与系统 label 的冷灰同一量级），正文、次要文字与主色同一色温；换强调色时跟着换。
const tintedGreys = accent => muselo.palette.greys('#ffffff', muselo.color.fromHsl(muselo.color.hsl(accent).h, 0.14, 0.135))

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#4d83af',
  theme: '#4d83af',
  light: ['#719cbf', '#8db0cc', '#a4c0d6', '#b6cdde', '#c5d7e5', '#d1dfea', '#dae5ee', '#e1eaf1', '#e7eef4', '#ffffff'],
  dark: ['#45769e', '#3e6a8e', '#385f80', '#325673', '#2d4d68', '#29455e', '#253e55', '#21384d', '#1e3245', '#1b2d3e'],
  grey: tintedGreys('#4d83af'),
}

// 没有壁纸时的底色：主色在白色里淡淡染上一层（约 7%），各页面连成一整片有主题感的纯色背景。
const canvas = accent => muselo.color.mix('#ffffff', accent, 0.07)

// 播放页当前歌词行用主色；主色在白底上不足 min（大字 3:1）时顺着深色阶取第一个够深的。
function readableAccent(palette, min) {
  const bg = palette['c-primary-light-1000']
  const keys = ['c-primary', ...muselo.palette.steps.map(s => `c-primary-dark-${s}`)]
  return palette[keys.find(k => muselo.color.contrast(palette[k], bg) >= min) || 'c-primary-dark-1000']
}

muselo.defineTheme({
  appearance: 'light',
  options: [
    muselo.options.accent(BASE.primary),
    muselo.options.background({ opacity: 1 }),
    muselo.options.typography(),
    muselo.options.buttons(),
    muselo.options.shape(),
    muselo.options.glass(),
    muselo.options.motion(),
    muselo.options.controls(),
    muselo.options.player(),
  ],
  render(ctx) {
    const o = ctx.options
    // 强调色保持默认时用原色阶，换色后按同样的规则重新生成。
    const base = muselo.color.equals(o.accent, BASE.primary)
      ? BASE
      : { ...muselo.palette.recolor(BASE, o.accent), grey: tintedGreys(o.accent) }
    const palette = muselo.palette.build(base)
    return {
      dark: false,
      palette,
      background: {
        app: palette['c-primary-light-600-alpha-600'],
        // 没选壁纸时用主色淡染的纯色作底（不透明度只对壁纸有意义）；选了壁纸时内容底板为白色，按不透明度透出壁纸。
        main: o.wallpaperImage ? muselo.color.alpha('#ffffff', o.surfaceOpacity) : canvas(o.accent),
        image: o.wallpaperImage || null,
      },
      badges: {
        primary: palette['c-primary'],
        // 无损音质与来源徽标：与主色同亮度（OKLCH L≈0.55）的一组邻近色与对比色，白底上文字均 ≥4.5:1。
        secondary: '#298084',
        tertiary: '#8d6b39',
      },
      colors: { lyricActive: readableAccent(palette, 3) },
      typography: muselo.typography.fromOptions(o),
      buttons: muselo.buttons.fromOptions(o),
      shape: muselo.shape.fromOptions(o),
      glass: muselo.glass.fromOptions(o),
      motion: muselo.motion.fromOptions(o),
      icons: muselo.icons.fromOptions(o),
      controls: muselo.controls.fromOptions(o),
      player: muselo.player.fromOptions(o),
    }
  },
})
