# 平台源编写说明

简体中文 | [English](./en/platform-source.md)

平台源提供在线平台的内容：搜索、歌单、排行榜、评论、歌手、专辑、歌词和封面。应用本身不内置任何平台接口，没有平台源时，首页歌单、排行榜和在线搜索都不显示，只保留收藏、本地音乐和网盘。

- 脚本头必须写 `@type platform`。
- 所有平台源同时运行。两个脚本声明了同一个平台时，源列表中靠前的优先。
- 约定每个平台一个脚本。
- 平台源只提供内容，播放链接来自[音乐源](./music-source.md)或[音频源](./audio-source.md)。

运行环境、`request` 和工具方法见[源脚本运行环境](./source-runtime.md)。

## 平台 id

| id | 平台 | id | 平台 |
| --- | --- | --- | --- |
| `kw` | 酷我音乐 | `bi` | 哔哩哔哩 |
| `kg` | 酷狗音乐 | `ty` | 听友FM |
| `tx` | QQ音乐 | `bs` | B站听书 |
| `wy` | 网易云音乐 | `yt` | 悦听 |
| `mg` | 咪咕音乐 | `qt` | 蜻蜓FM |
| | | `et` | 儿童 |

其他 id 会被忽略。

## 初始化

```js
/**
 * @name 示例平台
 * @description 演示用的平台源
 * @version 1.0.0
 * @type platform
 * @author 你的名字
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
  if (source !== 'kw' || !handler) throw new Error(`不支持的操作：${source} ${action}`)
  return handler(info)
})

send(EVENT_NAMES.inited, {
  sources: {
    kw: {
      type: 'platform',
      name: '酷我音乐',
      actions: Object.keys(handlers),
      songList: {
        sortList: [{ name: '最热', tid: 'hot', id: 'hot' }, { name: '最新', tid: 'new', id: 'new' }],
      },
      singer: { limit: 50 },
      album: { limit: 50 },
      detailUrl: 'http://www.kuwo.cn/play_detail/{songmid}',
    },
  },
})
```

每个平台的声明：

| 字段 | 说明 |
| --- | --- |
| `type` | 固定为 `platform` |
| `name` | 平台名称 |
| `actions` | 实现了的接口，见下文。没有列出的功能不会在应用里显示，例如没有 `comment.*` 时评论页显示「还没有评论」，没有 `album.songs` 时不显示专辑入口 |
| `songList.sortList` | 歌单的排序方式 `[{ name, tid, id }]` |
| `songList.multiSelectTagGroups` | 可选，允许多选的歌单分类分组，见[多选分类](#多选分类) |
| `singer.limit` | `singer.songs` 每页的歌曲数 |
| `album.limit` | `album.songs` 每页的歌曲数。接口一次返回整张专辑时，设得足够大（如 1000） |
| `detailUrl` | 歌曲详情页地址，分享时使用，见[详情页地址](#详情页地址) |

## 接口

处理函数返回 Promise，结果必须能被 JSON 序列化，会原样交给应用。抛出错误表示失败，错误会写进日志，界面显示「加载失败」。平台源的单次请求最长等待 90 秒，可以在一次请求里翻页或重试。

| action | info | 返回 |
| --- | --- | --- |
| `search.music` | `{ keyword, page, limit }` | `{ list: [musicInfo], allPage, total, limit, source }` |
| `search.tip` | `{ keyword }` | `[String]`，搜索联想词 |
| `search.hot` | `{}` | `{ source, list: [String] }`，热搜词 |
| `leaderboard.boards` | `{}` | `{ list: [{ id, name, bangid }], source }`，`id` 形如 `kw__93` |
| `leaderboard.list` | `{ bangid, page }` | `{ total, list: [musicInfo], limit, page, source }` |
| `songList.tags` | `{}` | `{ tags: [{ name, list: [{ parent_id, parent_name, id, name, source }], sortId? }], hotTag: [{ id, name, source }], source }` |
| `songList.list` | `{ sortId, tagId, page }` | `{ list: [歌单], total, page, limit, source }` |
| `songList.detail` | `{ id, page }` | `{ list: [musicInfo], page, limit, total, source, info: { name, img, desc, author, play_count } }` |
| `songList.search` | `{ keyword, page, limit }` | `{ list: [歌单], limit, total, source }` |
| `comment.latest` | `{ musicInfo, page, limit }` | `{ source, comments: [评论], total, page, limit, maxPage }` |
| `comment.hot` | `{ musicInfo, page, limit }` | 同上 |
| `singer.find` | `{ name }` | `{ id, name, img }`，找不到时返回 `null` |
| `singer.songs` | `{ id, page }` | `{ list: [musicInfo], total }` |
| `album.songs` | `{ id, page }` | `{ list: [musicInfo], total, info: { name, img, singer, desc } }` |
| `music.lyric` | `{ musicInfo }` | `{ lyric, tlyric, rlyric, muselolyric }`，LRC 文本，没有的给 `null` 或空串；逐字歌词也可以用 `lxlyric` 字段 |
| `music.pic` | `{ musicInfo }` | 封面链接字符串 |

`page` 都从 1 开始。

### 歌曲（musicInfo）

返回的歌曲统一使用下面的格式：

```js
{
  source: 'kw',
  songmid: '123456',            // 歌曲 id，播放时原样交给音乐源或音频源
  name: '歌名',
  singer: '歌手',               // 多位歌手用「、」连接
  albumName: '专辑名',
  albumId: '7890',              // album.songs 收到的 id 就是它
  interval: '03:45',            // 时长 mm:ss
  img: 'https://...',           // 封面，没有时给 null
  lrc: null,
  types: [{ type: '128k', size: '3.4M' }, { type: '320k', size: '8.6M' }],
  _types: { '128k': { size: '3.4M' }, '320k': { size: '8.6M' } },
  typeUrl: {},
}
```

- `types` 和 `_types` 列出平台提供的音质，取自 `128k`、`320k`、`flac`、`flac24bit`，酷狗的每项还要带 `hash`。
- 各平台另有附加字段，播放和取歌词时会用到：酷狗 `hash`，QQ音乐 `songId`、`strMediaMid`、`albumMid`，咪咕 `copyrightId`、`lrcUrl`、`mrcUrl`、`trcUrl`，哔哩哔哩 `aid`。
- `songmid` 的格式要与负责播放的音乐源或音频源一致。

### 歌单

```js
{ id, name, author, img, desc, play_count, time, grade, total, source }
```

`songList.list` 的 `tagId` 为空串表示「全部」。`songList.detail` 的 `id` 可能是歌单 id，也可能是用户粘贴的歌单链接，需要自己解析。

### 排行榜

应用按每页 30 首显示排行榜。`leaderboard.list` 应按平台自己的分页返回，并如实给出 `total` 和 `limit`。

如果某个榜单只能一次取完（例如脚本自己过滤了结果），就把整个榜单作为第 1 页返回，让 `total`、`limit` 都等于列表长度。不要返回少于 30 首却又声称还有下一页的结果，否则应用会显示「加载失败」。

### 评论

```js
{
  id, text, time, timeStr, location, userName, avatar, userId, likedCount,
  images: [],                          // 图片链接
  reply: [ /* 同样结构的回复 */ ],
  voice: { url, duration },            // 可选：语音评论的音频地址和时长（秒，未知为 null）
}
```

有 `voice` 时，应用会在评论下方显示可以点按播放的语音条。

### 专辑

`album.songs` 的 `id` 是你放进 musicInfo 的 `albumId`，原样传回。

- `list` 是该页的歌曲。接口一次返回整张专辑时，第 1 页返回全部，之后的页返回空列表，并把 `album.limit` 设得足够大。
- `total` 是专辑的歌曲总数。
- `info`：`name` 专辑名，`img` 封面（没有为 `null`），`singer` 歌手（多位用「、」连接），`desc` 简介（没有为空串）。
- id 无效或请求失败时抛出错误。

### 多选分类

声明了 `multiSelectTagGroups` 的平台，分类标签的 id 写成 `组:值`，例如 `t:46`、`s:hot`。用户选中的多个标签用 `|` 连接后作为 `tagId` 传给 `songList.list`。

`songList.tags` 的分组可以带 `sortId`，表示只在该排序下显示。切换排序时，应用会去掉不属于新排序的标签。

### 详情页地址

`detailUrl` 里的 `{字段}` 会替换成 musicInfo 的对应字段，`{字段|before:分隔符}` 取分隔符之前的部分。

也可以写成规则数组，按顺序使用第一个 `when`（匹配 songmid 的正则）成立的规则：

```js
detailUrl: [
  { when: '^au', url: 'https://www.bilibili.com/audio/{songmid}' },
  { url: 'https://www.bilibili.com/video/{songmid|before:_}' },
],
```

## 测试

```bash
node tool/platform_harness/run.mjs my-platform.js init
node tool/platform_harness/run.mjs my-platform.js kw search.music '{"keyword":"周杰伦","page":1,"limit":20}'
node tool/platform_harness/run.mjs my-platform.js batch '[["kw","search.hot",{}],["kw","leaderboard.boards",{}]]' --compact
```

导入后，平台源出现在「设置 › 源管理 › 平台」中，首页、排行榜和搜索里会出现对应平台。官方仓库 [muselo-source](https://gitee.com/veficos/muselo-source) 的 `platform/` 目录有各平台的完整实现，可以参考。
