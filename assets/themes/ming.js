/**
 * @name 黛青
 * @name:zh-tw 黛青
 * @name:en-us Ming
 * @id ming
 * @version 1.0.0
 * @author Muselo
 * @description 纯色浅色主题
 * @description:zh-tw 純色淺色主題
 * @description:en-us Solid light theme
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#336e7b',
  theme: '#336e7b',
  light: ['#5c8b95', '#7da2aa', '#97b5bb', '#acc4c9', '#bdd0d4', '#cad9dd', '#d5e1e4', '#dde7e9', '#e4eced', '#ffffff'],
  dark: ['#2e636f', '#295964', '#25505a', '#214851', '#1e4149', '#1b3b42', '#18353b', '#163035', '#142b30', '#12272b'],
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
    const base = muselo.color.equals(o.accent, BASE.primary) ? BASE : muselo.palette.recolor(BASE, o.accent)
    const palette = muselo.palette.build(base)
    return {
      dark: false,
      palette,
      background: {
        app: palette['c-primary-light-600-alpha-700'],
        main: muselo.color.alpha('rgb(255, 255, 255)', o.surfaceOpacity),
        image: o.wallpaperImage || null,
      },
      badges: {
        primary: palette['c-primary'],
        secondary: '#6376a2',
        tertiary: '#6376a2',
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
