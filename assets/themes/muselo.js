/**
 * @name 缪斯紫光
 * @name:zh-tw 繆斯紫光
 * @name:en-us Muselo
 * @id muselo
 * @version 1.2.0
 * @author Muselo
 * @description Muselo 品牌主题：淡紫渐变壁纸配半透明内容底板
 * @description:zh-tw Muselo 品牌主題：淡紫漸層桌布配半透明內容底板
 * @description:en-us Muselo brand theme: soft lilac gradient wallpaper with translucent panels
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#6c4ce6',
  theme: '#6c4ce6',
  light: ['#8970eb', '#a18cef', '#b4a3f2', '#c3b6f5', '#cfc4f7', '#d8d0f8', '#e0d9fa', '#e6e1fb', '#ebe7fc', '#ffffff'],
  dark: ['#6144cf', '#573eba', '#4f37a8', '#473297', '#402d88', '#39287a', '#34246e', '#2e2163', '#2a1d59', '#261a50'],
  grey: [
    '#f8f8fc', '#eeedf2', '#e3e2e8', '#d8d7de', '#cdccd4', '#c2c1ca', '#b8b6c0',
    '#adabb6', '#a2a0ac', '#9795a2', '#8c8a98', '#827f8e', '#777484', '#6c697a',
    '#615e70', '#565366', '#4c485c', '#413e52', '#363348', '#2b283e', '#201d34',
  ],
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
    muselo.options.background({ wallpaper: true, opacity: 0.42 }),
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
    const base = muselo.color.equals(o.accent, BASE.primary) ? BASE : muselo.palette.recolor(BASE, o.accent)
    const palette = muselo.palette.build(base)
    return {
      dark: false,
      palette,
      background: {
        app: palette['c-primary-light-600-alpha-700'],
        // 关掉壁纸、也没选自定义壁纸时用主色淡染的纯色作底（不透明度只对壁纸有意义）。
        main: o.wallpaperImage || o.wallpaper ? muselo.color.alpha('#ffffff', o.surfaceOpacity) : canvas(o.accent),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:muselo_light.jpg' : null),
      },
      badges: {
        primary: palette['c-primary'],
        // 无损音质与来源徽标：与主色同亮度（OKLCH L≈0.55）的一组邻近色与对比色，白底上文字均 ≥4.5:1。
        secondary: '#4c6ebd',
        tertiary: '#9d6304',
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
