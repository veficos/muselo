/**
 * @name 暗夜黑
 * @name:zh-tw 暗夜黑
 * @name:en-us Black
 * @id black
 * @version 1.1.0
 * @author Muselo
 * @description 深色主题：月夜壁纸配中性灰强调色
 * @description:zh-tw 深色主題：月夜桌布配中性灰強調色
 * @description:en-us Dark theme: moonlit wallpaper with a neutral grey accent
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#bebebe',
  theme: '#4b4b4b',
  // 最后一级是内容区底色：与主区 rgb(19, 19, 19) 一致（原 #313131 偏灰，抬高一层的播放条上次要文字不够 4.5:1）。
  light: ['#ababab', '#9a9a9a', '#8b8b8b', '#7d7d7d', '#717171', '#666666', '#5c5c5c', '#535353', '#4b4b4b', '#141414'],
  dark: ['#cbcbcb', '#d5d5d5', '#dddddd', '#e4e4e4', '#e9e9e9', '#ededed', '#f1f1f1', '#f4f4f4', '#f6f6f6', '#f8f8f8'],
  // 中性灰阶与「Muselo 深色」同一亮度（次要文字 c-450 ≈ #a2a2a2），抬高一层的播放条、面板上也够 4.5:1。
  grey: [
    '#555555', '#5e5e5e', '#666666', '#6f6f6f', '#777777', '#7f7f7f', '#888888',
    '#919191', '#999999', '#a2a2a2', '#aaaaaa', '#b2b2b2', '#bbbbbb', '#c3c3c3',
    '#cccccc', '#d5d5d5', '#dddddd', '#e6e6e6', '#eeeeee', '#f6f6f6', '#ffffff',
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
