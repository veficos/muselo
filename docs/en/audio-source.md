# Writing an audio source

[简体中文](../audio-source.md) | English

An audio source provides playback links for Bilibili, audiobook platforms and other audio platforms. Compared with music sources:

- The header must have `@type audio`.
- All audio sources run at the same time, and each script handles the platforms it declares. If two scripts declare the same platform, the one higher in the source list wins.
- Audiobook platforms (TingYou FM, Bilibili Audiobooks, YueTing, Qingting FM, Kids Stories) are never swapped for a same-name song from another platform, so their playback links come only from the audio source that handles them.

For the runtime, `request` and helper methods, see [the source script runtime](./source-runtime.md).

## Platform ids

| id | Platform | Qualities you can declare |
| --- | --- | --- |
| `bi` | Bilibili | `128k`, `320k` |
| `ty` | TingYou FM | `128k` |
| `bs` | Bilibili Audiobooks | `128k`, `320k` |
| `yt` | YueTing | `128k` |
| `qt` | Qingting FM | `128k` |
| `et` | Kids Stories | `128k` |

Platforms or qualities not in this list are ignored. Declaring music platforms such as Kuwo or QQ Music in an audio source has no effect; [music sources](./music-source.md) handle those.

## Complete example

```js
/**
 * @name Example audio source
 * @description An audio source for demonstration
 * @version 1.0.0
 * @type audio
 * @author Your name
 */
const { EVENT_NAMES, request, on, send } = globalThis.muselo ?? globalThis.lx

const httpFetch = (url, options = {}) => new Promise((resolve, reject) => {
  request(url, { method: 'GET', ...options }, (err, resp) => {
    if (err) return reject(err)
    resolve(resp)
  })
})

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  if (source !== 'ty') throw new Error('Unsupported platform: ' + source)
  if (action !== 'musicUrl') throw new Error('Unsupported action: ' + action)
  const resp = await httpFetch(`https://api.example.com/episode/${encodeURIComponent(info.musicInfo.songmid)}`)
  if (resp.statusCode === 429) throw new Error('Too many requests, please try again later')
  const url = resp.body?.data?.url
  if (!url) throw new Error('No playable audio')
  return url
})

send(EVENT_NAMES.inited, {
  sources: {
    ty: { name: 'TingYou FM', type: 'music', actions: ['musicUrl'], qualitys: ['128k'] },
  },
})
```

Note that each entry in `sources` still uses `type: 'music'`; it's a fixed value kept from the protocol. What makes the script an audio source is `@type audio` in the header.

## Handling requests

Audio sources only need to handle `musicUrl`. `info` is `{ type, musicInfo }`:

- `type`: the requested quality, one of the declared `qualitys`.
- `musicInfo`: song information; see [musicInfo in the music source guide](./music-source.md#musicinfo). Bilibili songs also carry `aid`.

Return an http(s) playback link of at most 2048 characters. On failure, throw an error; its message is shown to the user.

What `songmid` means is decided by the [platform source](./platform-source.md) that provides the platform's content, and both sides must agree. For example, Bilibili in the official repository uses:

- `BV id`: a single-part video, or the first part of a multi-part video.
- `BV id_cid`: a specific part of a multi-part video.
- `au<sid>`: an older song from the audio section.

## Tips

- **Link lifetime**: many audio platforms issue links that are only valid for a few minutes. If a link carries an expiry parameter such as `expire` or `deadline`, the app requests a new one 3 minutes before it expires. For short-lived links without such a parameter, you can cache them in your script and decide yourself when to fetch new ones.
- **Hotlink protection**: when playing or downloading Bilibili content, the app adds `Referer: https://www.bilibili.com/` automatically. If another platform's CDN requires specific headers, choose addresses that work without them.
- **Rate limits**: when you get a rate-limit response such as 429, throw the site's message as the error. Don't switch IPs, fake devices or get around risk controls.
- **Paid content**: for paid or members-only content you can't legitimately get, throw an error explaining why.

## Testing

```bash
node tool/platform_harness/run.mjs my-audio.js init
node tool/platform_harness/run.mjs my-audio.js ty musicUrl '{"type":"128k","musicInfo":{"source":"ty","songmid":"<episode id>","name":"Episode 1","singer":"Narrator"}}'
```

After import, the audio source appears in **Settings › Sources › Audio**. Play something from its platform to check it.
