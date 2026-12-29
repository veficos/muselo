# 音乐源编写说明

简体中文 | [English](./en/music-source.md)

音乐源负责给酷我、酷狗、QQ音乐、网易云和咪咕的歌曲提供播放链接。歌曲的搜索、歌单和歌词来自[平台源](./platform-source.md)，音乐源只在播放和下载时被调用。

- 同一时间只运行一个音乐源，由用户在「设置 › 源管理 › 音乐」中选择。
- 格式与洛雪音乐的自定义源兼容，洛雪音乐的音乐源脚本可以直接导入。
- 脚本头不写 `@type`（或写 `@type music`）。

运行环境、`request` 和工具方法见[源脚本运行环境](./source-runtime.md)。

## 完整示例

```js
/**
 * @name 示例音乐源
 * @description 演示用的音乐源
 * @version 1.0.0
 * @author 你的名字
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
  if (resp.statusCode !== 200 || !resp.body?.url) throw new Error('获取播放链接失败')
  return resp.body.url
}

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  if (action !== 'musicUrl') throw new Error('不支持的操作：' + action)
  return getMusicUrl(source, info.musicInfo, info.type)
})

send(EVENT_NAMES.inited, {
  sources: {
    kw: { name: '酷我音乐', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac', 'flac24bit'] },
    kg: { name: '酷狗音乐', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
    tx: { name: 'QQ音乐', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac', 'flac24bit'] },
    wy: { name: '网易云音乐', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
    mg: { name: '咪咕音乐', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac'] },
  },
})
```

## 声明支持的平台

`inited` 的 `sources` 里，每个平台一项：

| 字段 | 说明 |
| --- | --- |
| `type` | 固定为 `music` |
| `name` | 平台名称，可省略 |
| `actions` | 支持的操作。`kw`、`kg`、`tx`、`wy`、`mg` 只能是 `['musicUrl']` |
| `qualitys` | 能提供的音质，取自 `128k`、`320k`、`flac`、`flac24bit` |

- 只声明真正能用的平台和音质，应用只会按声明的音质请求。
- 声明了哔哩哔哩等音频平台也不会生效，这些平台由[音频源](./audio-source.md)负责。如果一个没写 `@type` 的脚本只声明了音频平台，应用会自动把它改为音频源。

### 本地歌曲

还可以声明 `local`，为没有封面、歌词的本地歌曲补全信息：

```js
local: { type: 'music', actions: ['musicUrl', 'lyric', 'pic'], qualitys: [] },
```

`local` 的 `qualitys` 传 `[]`。

## 处理请求

处理函数收到 `{ source, action, info }`。

### musicUrl

`info` 是 `{ type, musicInfo }`：

- `type`：请求的音质，是该平台 `qualitys` 中的一个；`local` 为 `null`。
- `musicInfo`：歌曲信息（见下文）。

返回播放链接字符串，必须以 `http://` 或 `https://` 开头，不超过 2048 个字符。拿不到链接时抛出错误，错误信息会显示给用户。

应用会缓存拿到的链接。链接里带有过期时间时（例如查询参数 `expire`、`expires`、`deadline`、`x-expires`、`x-oss-expires`、`e`，或 S3 签名参数），应用会在过期前 3 分钟重新请求。

### lyric（仅 `local`）

`info` 是 `{ musicInfo }`。返回 `{ lyric, tlyric, rlyric, muselolyric }`：

- `lyric`：LRC 歌词，必须是字符串，不超过 51200 个字符。
- `tlyric`：翻译，`rlyric`：罗马音，`muselolyric`：逐字歌词。都是可选字段，没有时给 `null`。`tlyric`、`rlyric` 不能超过 5120 个字符，`muselolyric` 不能超过 8192 个字符，超长的会被丢弃。洛雪音乐脚本返回的 `lxlyric` 也能识别，没有 `muselolyric` 时用它。

### pic（仅 `local`）

`info` 是 `{ musicInfo }`。返回封面图片的 http(s) 链接。

## musicInfo

| 字段 | 说明 |
| --- | --- |
| `source` | 平台 id |
| `songmid` | 歌曲 id |
| `name`、`singer`、`albumName` | 歌名、歌手、专辑名 |
| `albumId` | 专辑 id |
| `interval` | 时长，形如 `03:45` |
| `img` | 封面链接，可能为空串 |
| `types` | 平台提供的音质列表 `[{ type, size, hash? }]` |
| `_types` | 按音质索引的同一份信息 `{ '320k': { size, hash? } }` |

各平台另有附加字段：

| 平台 | 附加字段 |
| --- | --- |
| 酷狗 `kg` | `hash` |
| QQ音乐 `tx` | `songId`（数字 id）、`strMediaMid`、`albumMid` |
| 咪咕 `mg` | `copyrightId`、`lrcUrl`、`mrcUrl`、`trcUrl` |
| 本地 `local` | `filePath`、`ext` |

酷狗需要按音质取文件时，用 `_types[type].hash`。

## 测试

```bash
node tool/platform_harness/run.mjs my-source.js init
node tool/platform_harness/run.mjs my-source.js kw musicUrl '{"type":"320k","musicInfo":{"source":"kw","songmid":"123456","name":"歌名","singer":"歌手"}}'
```

导入应用后，在「设置 › 源管理 › 音乐」中选中它，再播放对应平台的歌曲即可验证。
