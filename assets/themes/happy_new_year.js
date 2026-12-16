/**
 * @name 新春
 * @name:zh-tw 新春
 * @name:en-us New Year
 * @id happy_new_year
 * @version 1.0.0
 * @author Muselo
 * @description 带壁纸的浅色主题
 * @description:zh-tw 附桌布的淺色主題
 * @description:en-us Light theme with a wallpaper
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#c0392b',
  theme: '#c0392b',
  light: ['#cd6155', '#d78177', '#df9a92', '#e5aea8', '#eabeb9', '#eecbc7', '#f1d5d2', '#f4dddb', '#f6e4e2', '#ffffff'],
  dark: ['#ad3327', '#9c2e23', '#8c2920', '#7e251d', '#71211a', '#661e17', '#5c1b15', '#531813', '#4b1611', '#44140f'],
  grey: [
    '#ffffff', '#f4f4f4', '#e9e9e9', '#dedede', '#d3d3d3', '#c8c8c8', '#bcbcbc',
    '#b1b1b1', '#a6a6a6', '#9b9b9b', '#909090', '#858585', '#7a7a7a', '#6f6f6f',
    '#646464', '#595959', '#4d4d4d', '#424242', '#373737', '#2c2c2c', '#212121',
  ],
}

muselo.defineTheme({
  appearance: 'light',
  options: [
    muselo.options.accent(BASE.primary),
    muselo.options.background({ wallpaper: true, opacity: 0.8 }),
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
        app: 'rgba(255, 255, 255, 0.15)',
        main: muselo.color.alpha('rgb(255, 255, 255)', o.surfaceOpacity),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:xnkl.png' : null),
      },
      badges: {
        primary: '#7fb575',
        secondary: '#dfbb6b',
        tertiary: palette['c-primary-light-100'],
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
