/**
 * @name 缪斯夜色
 * @name:zh-tw 繆斯夜色
 * @name:en-us Midnight
 * @id muselo_dark
 * @version 1.1.0
 * @author Muselo
 * @description Muselo 深色主题：星夜壁纸配柔和紫色强调色
 * @description:zh-tw Muselo 深色主題：星夜桌布配柔和紫色強調色
 * @description:en-us Muselo dark theme: starry night wallpaper with a soft purple accent
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#b09cff',
  theme: '#463a80',
  light: ['#9e8ce6', '#8f7ecf', '#8072ba', '#7366a7', '#685c97', '#5e5388', '#544b7a', '#4c436e', '#443c63', '#18152c'],
  dark: ['#c0b0ff', '#ccc0ff', '#d7ccff', '#dfd6ff', '#e5dfff', '#eae5ff', '#eeeaff', '#f2eeff', '#f4f2ff', '#f7f4ff'],
  grey: [
    '#56526e', '#5e5b75', '#67637d', '#6f6c84', '#78758b', '#807d92', '#89869a',
    '#918fa1', '#9a97a8', '#a2a0af', '#aba9b7', '#b3b1be', '#bbbac5', '#c4c2cc',
    '#cccbd4', '#d5d4db', '#dddce2', '#e6e5e9', '#eeeef1', '#f7f6f8', '#ffffff',
  ],
}

muselo.defineTheme({
  appearance: 'dark',
  options: [
    muselo.options.accent(BASE.primary),
    muselo.options.background({ wallpaper: true, opacity: 0.38 }),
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
    const base = muselo.color.equals(o.accent, BASE.primary) ? BASE : muselo.palette.recolor(BASE, o.accent, { dark: true })
    const palette = muselo.palette.build(base)
    return {
      dark: true,
      palette,
      background: {
        app: 'rgba(0, 0, 0, 0)',
        main: muselo.color.alpha('rgb(14, 12, 30)', o.surfaceOpacity),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:muselo_dark.jpg' : null),
      },
      badges: {
        primary: palette['c-primary-dark-200'],
        // 无损音质与来源徽标：与浅色版 Muselo 同色相（蓝、琥珀）的提亮版，深底上文字均 ≥10:1。
        secondary: '#9ebdff',
        tertiary: '#f4c26a',
      },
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
