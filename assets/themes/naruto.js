/**
 * @name 碧空
 * @name:zh-tw 碧空
 * @name:en-us Azure Sky
 * @id naruto
 * @version 1.0.0
 * @author Muselo
 * @description 带壁纸的浅色主题
 * @description:zh-tw 附桌布的淺色主題
 * @description:en-us Light theme with a wallpaper
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#5790a7',
  theme: '#5790a7',
  light: ['#79a6b9', '#94b8c7', '#a9c6d2', '#bad1db', '#c8dae2', '#d3e1e8', '#dce7ed', '#e3ecf1', '#e9f0f4', '#ffffff'],
  dark: ['#4e8296', '#467587', '#3f697a', '#395f6e', '#335663', '#2e4d59', '#294550', '#253e48', '#213841', '#1e323b'],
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
        image: o.wallpaperImage || (o.wallpaper ? 'asset:myzcbg.jpg' : null),
      },
      badges: {
        primary: palette['c-primary'],
        secondary: palette['c-primary-light-100'],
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
