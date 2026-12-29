# Writing a music source

[简体中文](../music-source.md) | English

A music source provides playback links for songs from Kuwo, Kugou, QQ Music, NetEase Cloud Music and Migu. Search, playlists and lyrics come from [platform sources](./platform-source.md); a music source is only called when a song is played or downloaded.

- Only one music source runs at a time. The user picks it in **Settings › Sources › Music**.
- The format is compatible with LX Music custom sources, so LX Music source scripts can be imported as they are.
- The header has no `@type` (or `@type music`).

For the runtime, `request` and helper methods, see [the source script runtime](./source-runtime.md).

## Complete example

```js
/**
 * @name Example music source
 * @description A music source for demonstration
 * @version 1.0.0
 * @author Your name
 */
const { EVENT_NAMES, request, on, send } = globalThis.muselo ?? globalThis.lx

const httpFetch = (url, options = {}) => new Promise((resolve, reject) => {
  request(url, { method: 'GET', ...options }, (err, resp) => {
    if (err) return reject(err)
    resolve(resp)
  })
})

const getMusicUrl = async (source, musicInfo, quality) => {
  const id = source === 'kg' ? musicInfo.hash : source === 'mg' ? musicInfo.copyrightId : musicInfo.songmid
  const resp = await httpFetch(`https://api.example.com/url?source=${source}&id=${encodeURIComponent(id)}&quality=${quality}`)
  if (resp.statusCode !== 200 || !resp.body?.url) throw new Error('Could not get a playback link')
  return resp.body.url
}

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  if (action !== 'musicUrl') throw new Error('Unsupported action: ' + action)
  return getMusicUrl(source, info.musicInfo, info.type)
})

send(EVENT_NAMES.inited, {
  sources: {
    kw: { name: 'Kuwo', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac', 'flac24bit'] },
    kg: { name: 'Kugou', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
    tx: { name: 'QQ Music', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac', 'flac24bit'] },
    wy: { name: 'NetEase Cloud Music', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
    mg: { name: 'Migu', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
  },
})
```

## Declaring platforms

In the `sources` of `inited`, add one entry per platform:

| Field | Description |
| --- | --- |
| `type` | Always `music` |
| `name` | Platform name, optional |
| `actions` | Supported actions. For `kw`, `kg`, `tx`, `wy` and `mg` this can only be `['musicUrl']` |
| `qualitys` | The qualities you can provide, from `128k`, `320k`, `flac` and `flac24bit` |

- Only declare platforms and qualities that actually work. The app only requests the qualities you declare.
- Declaring Bilibili or other audio platforms has no effect, because [audio sources](./audio-source.md) handle those. If a script without `@type` declares only audio platforms, the app turns it into an audio source automatically.

### Local songs

You can also declare `local` to fill in cover art and lyrics for local songs that lack them:

```js
local: { type: 'music', actions: ['musicUrl', 'lyric', 'pic'], qualitys: [] },
```

Pass `[]` as the `qualitys` of `local`.

## Handling requests

The handler receives `{ source, action, info }`.

### musicUrl

`info` is `{ type, musicInfo }`:

- `type`: the requested quality, one of that platform's `qualitys`; `null` for `local`.
- `musicInfo`: song information (see below).

Return the playback link as a string. It must start with `http://` or `https://` and be at most 2048 characters long. If you can't get a link, throw an error; its message is shown to the user.

The app caches the links it gets. If a link carries an expiry time (for example the query parameters `expire`, `expires`, `deadline`, `x-expires`, `x-oss-expires` or `e`, or S3 signature parameters), the app requests a new one 3 minutes before it expires.

### lyric (`local` only)

`info` is `{ musicInfo }`. Return `{ lyric, tlyric, rlyric, muselolyric }`:

- `lyric`: LRC lyrics. Must be a string of at most 51200 characters.
- `tlyric`: translation, `rlyric`: romanization, `muselolyric`: word-by-word lyrics. All optional; use `null` when missing. `tlyric` and `rlyric` can't exceed 5120 characters and `muselolyric` can't exceed 8192; longer ones are dropped. `lxlyric` returned by LX Music scripts is also accepted and used when `muselolyric` is missing.

### pic (`local` only)

`info` is `{ musicInfo }`. Return an http(s) link to the cover image.

## musicInfo

| Field | Description |
| --- | --- |
| `source` | Platform id |
| `songmid` | Song id |
| `name`, `singer`, `albumName` | Song title, singer, album name |
| `albumId` | Album id |
| `interval` | Duration, like `03:45` |
| `img` | Cover link, may be an empty string |
| `types` | Qualities the platform offers: `[{ type, size, hash? }]` |
| `_types` | The same information keyed by quality: `{ '320k': { size, hash? } }` |

Some platforms add extra fields:

| Platform | Extra fields |
| --- | --- |
| Kugou `kg` | `hash` |
| QQ Music `tx` | `songId` (numeric id), `strMediaMid`, `albumMid` |
| Migu `mg` | `copyrightId`, `lrcUrl`, `mrcUrl`, `trcUrl` |
| Local `local` | `filePath`, `ext` |

When Kugou needs a file for a specific quality, use `_types[type].hash`.

## Testing

```bash
node tool/platform_harness/run.mjs my-source.js init
node tool/platform_harness/run.mjs my-source.js kw musicUrl '{"type":"320k","musicInfo":{"source":"kw","songmid":"123456","name":"Song","singer":"Singer"}}'
```

After importing it into the app, select it in **Settings › Sources › Music** and play a song from one of its platforms.
