/**
 * @name 暗夜黑
 * @name:zh-tw 暗夜黑
 * @name:en-us Black
 * @id black
 * @version 1.0.0
 * @author Muselo
 * @description 深色主题：月夜壁纸配中性灰强调色
 * @description:zh-tw 深色主題：月夜桌布配中性灰強調色
 * @description:en-us Dark theme: moonlit wallpaper with a neutral grey accent
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#bebebe',
  theme: '#4b4b4b',
  light: ['#ababab', '#9a9a9a', '#8b8b8b', '#7d7d7d', '#717171', '#666666', '#5c5c5c', '#535353', '#4b4b4b', '#313131'],
  dark: ['#cbcbcb', '#d5d5d5', '#dddddd', '#e4e4e4', '#e9e9e9', '#ededed', '#f1f1f1', '#f4f4f4', '#f6f6f6', '#f8f8f8'],
  grey: [
    '#5c5c5c', '#616161', '#666666', '#6b6b6b', '#717171', '#777777', '#7d7d7d',
    '#848484', '#8b8b8b', '#929292', '#9a9a9a', '#a2a2a2', '#aaaaaa', '#b3b3b3',
    '#bcbcbc', '#c6c6c6', '#d0d0d0', '#dbdbdb', '#e6e6e6', '#f2f2f2', '#ffffff',
  ],
}

muselo.defineTheme({
  appearance: 'dark',
  options: [
    muselo.options.accent(BASE.primary),
    muselo.options.background({ wallpaper: true, opacity: 0.95 }),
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
        main: muselo.color.alpha('rgb(19, 19, 19)', o.surfaceOpacity),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:landingMoon.png' : null),
      },
      badges: {
        primary: palette['c-primary-dark-200'],
        secondary: palette['c-primary'],
        tertiary: palette['c-primary-dark-300'],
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
