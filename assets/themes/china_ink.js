/**
 * @name 水墨
 * @name:zh-tw 水墨
 * @name:en-us China Ink
 * @id china_ink
 * @version 1.0.0
 * @author Muselo
 * @description 带壁纸的浅色主题
 * @description:zh-tw 附桌布的淺色主題
 * @description:en-us Light theme with a wallpaper
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#2f2f2f',
  theme: '#2f2f2f',
  light: ['#595959', '#7a7a7a', '#959595', '#aaaaaa', '#bbbbbb', '#c9c9c9', '#d4d4d4', '#dddddd', '#e4e4e4', '#ffffff'],
  dark: ['#2a2a2a', '#262626', '#222222', '#1f1f1f', '#1c1c1c', '#191919', '#171717', '#151515', '#131313', '#111111'],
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
        app: 'rgba(255, 255, 255, 0)',
        main: muselo.color.alpha('rgb(255, 255, 255)', o.surfaceOpacity),
        image: o.wallpaperImage || (o.wallpaper ? 'asset:china_ink.jpg' : null),
      },
      badges: {
        primary: 'rgba(137, 70, 70, 1)',
        secondary: 'rgba(67, 139, 65, 1)',
        tertiary: 'rgba(132, 135, 65, 1)',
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
