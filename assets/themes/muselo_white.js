/**
 * @name 纯白
 * @name:zh-tw 純白
 * @name:en-us Pure White
 * @id muselo_white
 * @version 1.1.0
 * @author Muselo
 * @description 默认浅色主题：纯白底色配紫色强调色
 * @description:zh-tw 預設淺色主題：純白底色配紫色強調色
 * @description:en-us Default light theme: pure white with a purple accent
 */

// 基础色阶：主色、主题色块、两个方向各 10 级与 21 级灰阶；各级透明度色由运行时派生。
const BASE = {
  primary: '#6342e2',
  theme: '#ffffff',
  light: ['#8268e8', '#9b86ec', '#af9ef0', '#bfb2f3', '#ccc1f5', '#d6cdf7', '#ded7f9', '#e5dffa', '#eae6fb', '#ffffff'],
  dark: ['#593bcb', '#5035b7', '#4830a5', '#412b94', '#3a2785', '#352378', '#2f206c', '#2b1c61', '#261a58', '#23174f'],
  grey: [
    '#ffffff', '#f3f3f4', '#e8e8e8', '#dcdcdd', '#d1d1d1', '#c5c5c6', '#bababa',
    '#aeaeaf', '#a3a3a3', '#979798', '#8c8c8d', '#808081', '#747476', '#69696a',
    '#5d5d5f', '#525253', '#464648', '#3b3b3c', '#2f2f31', '#242425', '#18181a',
  ],
}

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
    muselo.options.background({ opacity: 0.92 }),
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
        app: 'rgb(255, 255, 255)',
        main: muselo.color.alpha('rgb(255, 255, 255)', o.surfaceOpacity),
        image: o.wallpaperImage || null,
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
