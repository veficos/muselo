# Muselo theme plugins (API v1)

[简体中文](../theme-plugin.md) | English

Every Muselo theme is a JavaScript script. The script only turns the user's options into theme data; Muselo draws the interface itself. The 15 built-in themes are in `assets/themes/` and make good templates.

## How it runs

- Every describe or render call runs in a fresh QuickJS context. The host runs `assets/script/theme-runtime.js` first, then the theme script.
- The sandbox only allows pure computation: no network, files or timers, and no `require` or `import`. `console.*` does nothing.
- A single task is stopped after 3 seconds, and memory is capped at 32 MB. A script can't be larger than 1 MB.
- Results are cached. describe is cached by script hash; render is cached by script, options, light or dark mode, platform and language. render should be a pure function: the same input must give the same output.

## Script structure

```js
/**
 * @name 晴空
 * @name:zh-tw 晴空
 * @name:en-us Clear Sky
 * @id clear_sky
 * @version 1.0.0
 * @author Your name
 * @description A light theme with blue accents
 * @homepage https://example.com
 */

muselo.defineTheme({
  appearance: 'light',            // light | dark | both
  options: [
    muselo.options.accent('#2f7cf6'),
    muselo.options.background({ opacity: 0.92 }),
    muselo.options.typography(),
  ],
  render(ctx) {
    const o = ctx.options
    const palette = muselo.palette.build({
      primary: o.accent,
      ...muselo.palette.ramps(o.accent),
      grey: muselo.palette.greys('#ffffff', '#141414'),
    })
    return {
      palette,
      background: {
        main: muselo.color.alpha('#ffffff', o.surfaceOpacity),
        image: o.wallpaperImage || null,
      },
      typography: muselo.typography.fromOptions(o),
    }
  },
})
```

The header comment must be the first block comment in the file, and `@name` is required.

- Tags with a language suffix, such as `@name:zh-tw` and `@name:en-us`, give the name in each language.
- `@description` can take a language suffix too.
- `@id` sets the theme's identity after import. An imported theme's id is `ext_<@id>`; importing a script with the same `@id` again updates it in place and keeps the user's settings. Without `@id`, the id is generated from the name and author.

## `muselo.defineTheme(def)`

Each script can call it only once.

| Field | Description |
| --- | --- |
| `appearance` | `light`, `dark` or `both`. Decides which list the theme appears in; with `both` it appears in both, and `ctx.dark` tells you which side is being rendered. |
| `options` | An array of option definitions. Nested arrays are flattened. Muselo builds the settings UI from it. |
| `render(ctx)` | Returns the theme data (see below). |

What `ctx` contains:

- `dark`
- `options`: validated option values; invalid values are replaced with defaults.
- `platform`: `android`, `ios`, `windows` or `linux`. The desktop versions (`windows`, `linux`) use a mouse, have freely resizable windows, and show the interface at its design size 1:1. Scripts that only tell `ios` apart from everything else take the non-iOS branch on desktop.
- `locale`: for example `zh-cn`.
- `apiVersion`

## Options

Every option has these common fields:

- `type`, `key` (required)
- `label`, `description`: a string, or a multilingual object made with `muselo.L(Simplified Chinese, Traditional Chinese, English)`.
- `section`: the group. `color`, `background`, `typography`, `buttons`, `shape`, `glass`, `motion`, `controls` and `player` use built-in titles; you can also use any multilingual text.
- `default`

| type | Extra fields | Value | UI |
| --- | --- | --- | --- |
| `color` | | `rgb()` / `rgba()` string | Color picker (hue, saturation, brightness, hex, common colors) |
| `switch` | | Boolean | Switch |
| `select` | `items: [{value, label}]` | String | Action list |
| `slider` | `min`, `max`, `step`, `format: 'percent'` | Number | Slider, applied on release |
| `text` | `placeholder`, `maxLength` | String | Text field |
| `image` | | `file:<name>` or an empty string | Pick an image from photos or files |

Built-in option presets:

- `muselo.options.accent(defaultColor)`: key `accent`.
- `muselo.options.background({ wallpaper, opacity })`: keys `wallpaper` (only with `wallpaper: true`), `wallpaperImage` and `surfaceOpacity`.
- `muselo.options.typography()`: keys `fontFamily` and `textScale`.
- `muselo.options.buttons({ shape, fill })`: keys `buttonShape` and `buttonFill`.
- `muselo.options.shape({ radius, spacing })`: keys `cornerRadius` (0–2) and `spacing` (`compact` / `regular` / `relaxed`).
- `muselo.options.glass({ style, blur, density })`: keys `glassStyle` (`glass` / `plain` / `flat`), `glassBlur` (0–40) and `glassDensity` (-1–1).
- `muselo.options.motion({ scale, iconStyle })`: keys `motionScale` (`0` off, `0.7`, `1`, `1.4`) and `iconStyle` (`default` / `outline` / `fill`).
- `muselo.options.controls({ chip, headerButtons, headerTiles })`: keys `chipStyle` (`tinted` / `solid` / `outline`), `headerButtons` (`glass` / `plain`) and `headerTiles` (switch).
- `muselo.options.player({ progress, lyricDim })`: keys `progressStyle` (`ios` / `classic`) and `lyricDim` (0.2–1).

## What render returns

| Field | Description |
| --- | --- |
| `palette` | The palette. It needs at least `c-primary`; missing keys are filled in from the primary color. The full key set: `c-primary` and its 9 alpha levels `-alpha-100…900`; `c-primary-light-100…1000` and `c-primary-dark-100…1000`, each also with 9 alpha levels; `c-theme`; and the greys `c-000…c-1000` (21 levels). Grey `c-850` is the body text color, `c-450` the secondary text color, and `c-primary-light-1000` the page background. |
| `swatch` | The color chip in the theme list. Defaults to `c-theme`. |
| `dark` | Optional; follows `ctx.dark` by default. |
| `background.app` | The overall base color laid over the wallpaper. |
| `background.main` | The color of content panels such as lists and cards. |
| `background.image` | `asset:<built-in wallpaper>`, `file:<image the user picked>` (from an image option), `https://…` or `null`. |
| `background.position`, `background.size` | Default to `center` and `cover`. |
| `badges.primary`, `badges.secondary`, `badges.tertiary` | Tag colors; the primary color by default. |
| `typography` | Best built with `muselo.typography.build({ family, scale, sizes })` or `fromOptions(o)`. `family` can be `system`, `serif`, `monospace`, `condensed` or a specific font name; `scale` ranges from 0.7 to 1.5; `sizes` overrides the type scale `display, title1, title2, title3, heading, body, callout, subhead, text, label, caption, caption2, micro` (in pt). |
| `buttons` | `muselo.buttons.build()` or `fromOptions(o)`: button shape, primary and secondary button fills, font weight and colors. |
| `shape` | `{ radius, spacing }`: global corner-radius factor (0 square to 2) and spacing density (0.75–1.35), both 1 by default. Also overrides corner radii hard-coded on individual pages. |
| `glass` | `{ blur, density, sheen, stroke, shadow, flat }`: glass blur radius (0–40, default 16), tint density (-1–1), and sheen, stroke and shadow switches. With `flat: true` the background is not sampled and opaque panels are used instead. |
| `motion` | `{ scale }`: animation duration factor (0–2); 0 turns animations off. |
| `icons` | `{ style }`: `default` (filled playback controls, outlined elsewhere), `outline` (all outlined) or `fill` (all filled). |
| `controls` | `muselo.controls.build({ chip, headerButtons, headerTiles })` or `fromOptions(o)`: selected filter chip style (`tinted` light primary background, `solid` solid primary, `outline` primary border), page header buttons (`glass` round glass buttons, `plain` plain primary icons), and whether colored icon tiles appear before the "My Lists" and "Charts" titles. If omitted, the iOS defaults apply: tinted, round glass buttons, no icon tiles. |
| `player` | `muselo.player.build({ progress, lyricDim })` or `fromOptions(o)`: the progress bar on the now-playing screen (`ios` thin bar that thickens while dragging; `classic` with a knob) and the opacity of non-current lyric lines (0.2–1, default 0.6). |
| `colors` | Overrides semantic colors; only include the keys you change: `fill, separator, surface, surfaceStroke, highlight, controlTrack, pressHighlight, labelTertiary, labelDisabled, destructive, success, warning, scrim, sheetScrim, drawerScrim, shadow, artworkShadow, artworkScrim, onArtwork, toast, onToast, searchField, favorite, listDefault, listLove, listTemp, chart, glassTint, lyricActive, lyricInactive, textShadow` (`lyricActive` / `lyricInactive` are the text colors of the current and other lyric lines on the now-playing screen; `textShadow` is the shadow color when "text shadow" is on). Constant: `muselo.colorKeys`. |
| `code` | Code viewer colors: `surface, header, border, gutter, gutterBg, plain, comment, docTag, keyword, constant, string, number, func, prop`; GitHub style by default. Constant: `muselo.codeKeys`. |
| `lyric` | `{ played, unplayed, shadow }`: desktop lyric colors when they follow the theme; `played` defaults to the accent color. |

Colors can be written as `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb()`, `rgba()`, `hsl()`, `hsla()` or an `{r,g,b,a}` object.

Muselo derives another layer of semantic colors on top of the theme. When text doesn't have enough contrast with its background, it is adjusted to meet WCAG, so a theme can't make text unreadable.

## Helper functions

- `muselo.color`: `parse`, `isColor`, `format`, `toHex`, `alpha(c, a)`, `mix(a, b, t)`, `lighten`, `darken`, `luminance`, `contrast`, `equals`, `hsl`, `fromHsl(h, s, l, a)`.
- `muselo.palette`:
  - `build(spec)`: spec is `{primary, theme?, light[10], dark[10], grey[21]}`; builds a full palette.
  - `ramps(primary, {dark, end})`: builds ramps in both directions from the primary color.
  - `greys(from, to)`
  - `recolor(base, primary, {dark})`: swaps the primary color while keeping the base's end points and greys.
  - Constants `steps`, `alphaSteps`, `greyKeys`.
- `muselo.typography`: `sizes`, `families`, `build`, `fromOptions`.
- `muselo.buttons`, `muselo.shape`, `muselo.glass`, `muselo.motion`, `muselo.icons`, `muselo.controls`, `muselo.player`: each has `build` and `fromOptions(o, extra)`.
- `muselo.L(zhCN, zhTW, enUS)`: builds multilingual text.

## Importing and sharing

In **Settings › Appearance › Manage & Import Themes**, you can import from a link, the clipboard (a link or the full script) or a `.js` file. Before importing, Muselo runs describe once and render once with the default options; if either fails, the import is refused and the error is shown.

Themes imported from a link can be checked for updates: Muselo downloads the link again and replaces the script if it changed, keeping the user's settings.

## Local debugging

Built-in themes can be rendered with Node, matching the results in the app:

```sh
node tool/render_builtin_themes.mjs          # regenerate test/fixtures/builtin_themes.json
node tool/render_builtin_themes.mjs --check  # check the fixtures are up to date
flutter test test/theme_tokens_test.dart     # check contrast for every built-in theme
```

After changing a built-in theme or the runtime, regenerate the fixtures and run the tests.
