/**
 * @name 中秋
 * @name:zh-tw 中秋
 * @name:en-us Mid-Autumn
 * @id mid_autumn
 * @version 1.0.0
 * @author Muselo
 * @description 带壁纸的浅色主题
 * @description:zh-tw 附桌布的淺色主題
 * @description:en-us Light theme with a wallpaper
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#4a3752',
  theme: '#4a3752',
  light: ['#6e5f75', '#8b7f91', '#a299a7', '#b5adb9', '#c4bdc7', '#d0cad2', '#d9d5db', '#e1dde2', '#e7e4e8', '#ffffff'],
  dark: ['#43324a', '#3c2d43', '#36293c', '#312536', '#2c2131', '#281e2c', '#241b28', '#201824', '#1d1620', '#1a141d'],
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
    muselo.options.background({ wallpaper: true, opacity: 0.9 }),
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
        app: 'rgba(255, 255, 255, 0)',
        main: muselo.color.alpha('rgb(255, 255, 255)', o.surfaceOpacity),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:jqbg.jpg' : null),
      },
      badges: {
        primary: palette['c-primary'],
        secondary: '#af9479',
        tertiary: '#af9479',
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
