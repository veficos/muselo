# Writing a platform source

[简体中文](../platform-source.md) | English

A platform source provides content from an online platform: search, playlists, charts, comments, singers, albums, lyrics and cover art. The app has no built-in platform APIs. Without a platform source, the home playlists, charts and online search are hidden, leaving only Favorites, local music and cloud drives.

- The header must have `@type platform`.
- All platform sources run at the same time. If two scripts declare the same platform, the one higher in the source list wins.
- By convention, write one script per platform.
- Platform sources only provide content. Playback links come from [music sources](./music-source.md) or [audio sources](./audio-source.md).

For the runtime, `request` and helper methods, see [the source script runtime](./source-runtime.md).

## Platform ids

| id | Platform | id | Platform |
| --- | --- | --- | --- |
| `kw` | Kuwo | `bi` | Bilibili |
| `kg` | Kugou | `ty` | TingYou FM |
| `tx` | QQ Music | `bs` | Bilibili Audiobooks |
| `wy` | NetEase Cloud Music | `yt` | YueTing |
| `mg` | Migu | `qt` | Qingting FM |
| | | `et` | Kids Stories |

Other ids are ignored.

## Initialization

```js
/**
 * @name Example platform
 * @description A platform source for demonstration
 * @version 1.0.0
 * @type platform
 * @author Your name
 */
const { EVENT_NAMES, request, on, send } = globalThis.muselo ?? globalThis.lx

const handlers = {
  'search.music': async ({ keyword, page, limit }) => { /* ... */ },
  'search.hot': async () => { /* ... */ },
  'leaderboard.boards': async () => { /* ... */ },
  'leaderboard.list': async ({ bangid, page }) => { /* ... */ },
}

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  const handler = handlers[action]
  if (source !== 'kw' || !handler) throw new Error(`Unsupported action: ${source} ${action}`)
  return handler(info)
})

send(EVENT_NAMES.inited, {
  sources: {
    kw: {
      type: 'platform',
      name: 'Kuwo',
      actions: Object.keys(handlers),
      songList: {
        sortList: [{ name: 'Popular', tid: 'hot', id: 'hot' }, { name: 'Newest', tid: 'new', id: 'new' }],
      },
      singer: { limit: 50 },
      album: { limit: 50 },
      detailUrl: 'http://www.kuwo.cn/play_detail/{songmid}',
    },
  },
})
```

Each platform's declaration:

| Field | Description |
| --- | --- |
| `type` | Always `platform` |
| `name` | Platform name |
| `actions` | The APIs you implement; see below. Features you don't list are hidden in the app. For example, without `comment.*` the comments page shows "No comments yet", and without `album.songs` there is no album entry |
| `songList.sortList` | Playlist sort options: `[{ name, tid, id }]` |
| `songList.multiSelectTagGroups` | Optional. Playlist tag groups that allow multiple selection; see [multi-select tags](#multi-select-tags) |
| `singer.limit` | Songs per page for `singer.songs` |
| `album.limit` | Songs per page for `album.songs`. If the API returns a whole album at once, set it high enough (for example 1000) |
| `detailUrl` | Song detail page URL, used when sharing; see [detail page URL](#detail-page-url) |

## APIs

The handler returns a Promise. The result must be JSON-serializable and is passed to the app as is. Throwing an error means failure: the error is logged and the screen shows "Couldn't Load". A single platform source request can take up to 90 seconds, so you can page through results or retry within one request.

| action | info | Returns |
| --- | --- | --- |
| `search.music` | `{ keyword, page, limit }` | `{ list: [musicInfo], allPage, total, limit, source }` |
| `search.tip` | `{ keyword }` | `[String]`, search suggestions |
| `search.hot` | `{}` | `{ source, list: [String] }`, trending searches |
| `leaderboard.boards` | `{}` | `{ list: [{ id, name, bangid }], source }`; `id` looks like `kw__93` |
| `leaderboard.list` | `{ bangid, page }` | `{ total, list: [musicInfo], limit, page, source }` |
| `songList.tags` | `{}` | `{ tags: [{ name, list: [{ parent_id, parent_name, id, name, source }], sortId? }], hotTag: [{ id, name, source }], source }` |
| `songList.list` | `{ sortId, tagId, page }` | `{ list: [playlist], total, page, limit, source }` |
| `songList.detail` | `{ id, page }` | `{ list: [musicInfo], page, limit, total, source, info: { name, img, desc, author, play_count } }` |
| `songList.search` | `{ keyword, page, limit }` | `{ list: [playlist], limit, total, source }` |
| `comment.latest` | `{ musicInfo, page, limit }` | `{ source, comments: [comment], total, page, limit, maxPage }` |
| `comment.hot` | `{ musicInfo, page, limit }` | Same as above |
| `singer.find` | `{ name }` | `{ id, name, img }`, or `null` if not found |
| `singer.songs` | `{ id, page }` | `{ list: [musicInfo], total }` |
| `album.songs` | `{ id, page }` | `{ list: [musicInfo], total, info: { name, img, singer, desc } }` |
| `music.lyric` | `{ musicInfo }` | `{ lyric, tlyric, rlyric, muselolyric }`, LRC text; use `null` or an empty string when missing. The word-by-word lyrics can also be in `lxlyric` |
| `music.pic` | `{ musicInfo }` | Cover link as a string |

`page` always starts at 1.

### Songs (musicInfo)

Every song you return uses this format:

```js
{
  source: 'kw',
  songmid: '123456',            // song id, passed as is to the music or audio source for playback
  name: 'Song title',
  singer: 'Singer',             // join multiple singers with "、"
  albumName: 'Album',
  albumId: '7890',              // this is the id album.songs receives
  interval: '03:45',            // duration mm:ss
  img: 'https://...',           // cover; null if none
  lrc: null,
  types: [{ type: '128k', size: '3.4M' }, { type: '320k', size: '8.6M' }],
  _types: { '128k': { size: '3.4M' }, '320k': { size: '8.6M' } },
  typeUrl: {},
}
```

- `types` and `_types` list the qualities the platform offers, from `128k`, `320k`, `flac` and `flac24bit`. For Kugou, every entry also carries a `hash`.
- Some platforms add extra fields used for playback and lyrics: Kugou `hash`; QQ Music `songId`, `strMediaMid`, `albumMid`; Migu `copyrightId`, `lrcUrl`, `mrcUrl`, `trcUrl`; Bilibili `aid`.
- The format of `songmid` must match what the music or audio source for playback expects.

### Playlists

```js
{ id, name, author, img, desc, play_count, time, grade, total, source }
```

An empty `tagId` in `songList.list` means "all". The `id` of `songList.detail` can be a playlist id or a playlist link the user pasted, which you need to parse yourself.

### Charts

The app shows charts 30 songs per page. `leaderboard.list` should page the way the platform does and report `total` and `limit` accurately.

If a chart can only be fetched in one go (for example because the script filters the results itself), return the whole chart as page 1 with `total` and `limit` both equal to the list length. Don't return fewer than 30 songs while claiming there's a next page, or the app shows "Couldn't Load".

### Comments

```js
{
  id, text, time, timeStr, location, userName, avatar, userId, likedCount,
  images: [],                          // image links
  reply: [ /* replies with the same structure */ ],
  voice: { url, duration },            // optional: voice comment audio URL and duration (seconds, null if unknown)
}
```

When `voice` is present, the app shows a tappable voice bar under the comment.

### Albums

The `id` of `album.songs` is the `albumId` you put in musicInfo, passed back unchanged.

- `list` holds the songs on that page. If the API returns the whole album at once, return everything on page 1 and an empty list on later pages, and set `album.limit` high enough.
- `total` is the number of songs on the album.
- `info`: `name` album name, `img` cover (`null` if none), `singer` singers (joined with "、"), `desc` description (empty string if none).
- Throw an error when the id is invalid or the request fails.

### Multi-select tags

For platforms that declare `multiSelectTagGroups`, tag ids are written as `group:value`, for example `t:46` or `s:hot`. The selected tags are joined with `|` and passed to `songList.list` as `tagId`.

A group in `songList.tags` can carry a `sortId`, meaning it only shows under that sort option. When the user switches sort options, the app drops tags that don't belong to the new one.

### Detail page URL

In `detailUrl`, `{field}` is replaced with that musicInfo field, and `{field|before:separator}` takes the part before the separator.

It can also be an array of rules. The first rule whose `when` (a regular expression matched against songmid) matches is used:

```js
detailUrl: [
  { when: '^au', url: 'https://www.bilibili.com/audio/{songmid}' },
  { url: 'https://www.bilibili.com/video/{songmid|before:_}' },
],
```

## Testing

```bash
node tool/platform_harness/run.mjs my-platform.js init
node tool/platform_harness/run.mjs my-platform.js kw search.music '{"keyword":"Jay Chou","page":1,"limit":20}'
node tool/platform_harness/run.mjs my-platform.js batch '[["kw","search.hot",{}],["kw","leaderboard.boards",{}]]' --compact
```

After import, the platform source appears in **Settings › Sources › Platform**, and its platform shows up on the home page, in charts and in search. The `platform/` folder of the official [muselo-source](https://gitee.com/veficos/muselo-source) repository has complete implementations for every platform.
