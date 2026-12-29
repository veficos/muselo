# 音频源编写说明

简体中文 | [English](./en/audio-source.md)

音频源负责给哔哩哔哩、有声书等音频平台的内容提供播放链接。与音乐源相比：

- 脚本头必须写 `@type audio`。
- 所有音频源同时运行，每个脚本负责自己声明的平台。两个脚本声明了同一个平台时，源列表中靠前的优先。
- 有声书平台（听友FM、B站听书、悦听、蜻蜓FM、儿童）不会自动换成其他平台的同名歌曲，播放链接只来自负责该平台的音频源。

运行环境、`request` 和工具方法见[源脚本运行环境](./source-runtime.md)。

## 平台 id

| id | 平台 | 可声明的音质 |
| --- | --- | --- |
| `bi` | 哔哩哔哩 | `128k`、`320k` |
| `ty` | 听友FM | `128k` |
| `bs` | B站听书 | `128k`、`320k` |
| `yt` | 悦听 | `128k` |
| `qt` | 蜻蜓FM | `128k` |
| `et` | 儿童 | `128k` |

声明列表外的平台或音质会被忽略。音频源声明酷我、QQ音乐等音乐平台也不会生效，那些平台由[音乐源](./music-source.md)负责。

## 完整示例

```js
/**
 * @name 示例音频源
 * @description 演示用的音频源
 * @version 1.0.0
 * @type audio
 * @author 你的名字
 */
const { EVENT_NAMES, request, on, send } = globalThis.muselo ?? globalThis.lx

const httpFetch = (url, options = {}) => new Promise((resolve, reject) => {
  request(url, { method: 'GET', ...options }, (err, resp) => {
    if (err) return reject(err)
    resolve(resp)
  })
})

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  if (source !== 'ty') throw new Error('不支持的平台：' + source)
  if (action !== 'musicUrl') throw new Error('不支持的操作：' + action)
  const resp = await httpFetch(`https://api.example.com/episode/${encodeURIComponent(info.musicInfo.songmid)}`)
  if (resp.statusCode === 429) throw new Error('请求太频繁，请稍后再试')
  const url = resp.body?.data?.url
  if (!url) throw new Error('没有可播放的音频')
  return url
})

send(EVENT_NAMES.inited, {
  sources: {
    ty: { name: '听友FM', type: 'music', actions: ['musicUrl'], qualitys: ['128k'] },
  },
})
```

注意 `sources` 里每项的 `type` 仍然写 `music`，这是协议沿用的固定值。决定脚本种类的是脚本头的 `@type audio`。

## 处理请求

音频源只需要处理 `musicUrl`。`info` 是 `{ type, musicInfo }`：

- `type`：请求的音质，是声明的 `qualitys` 中的一个。
- `musicInfo`：歌曲信息，字段见[音乐源说明里的 musicInfo](./music-source.md#musicinfo)。哔哩哔哩的歌曲另带 `aid`。

返回 http(s) 播放链接，不超过 2048 个字符；失败时抛出错误，错误信息会显示给用户。

`songmid` 的含义由提供该平台内容的[平台源](./platform-source.md)决定，两边要约定一致。例如官方仓库的哔哩哔哩：

- `BV号`：单 P 视频，或多 P 视频的第一 P。
- `BV号_cid`：多 P 视频中的某一 P。
- `au<sid>`：音频区的旧歌曲。

## 编写建议

- **链接时效**：很多音频平台的链接只在几分钟内有效。链接里带有 `expire`、`deadline` 等过期参数时，应用会在过期前 3 分钟重新请求。没有这类参数的短时链接，可以在脚本里缓存，再按时效自己决定什么时候重新获取。
- **防盗链**：应用播放和下载哔哩哔哩的内容时会自动带上 `Referer: https://www.bilibili.com/`。其他平台的 CDN 如果要求特定请求头，请选择不需要请求头就能访问的地址。
- **频率限制**：遇到 429 等限流响应时，把站点给出的提示作为错误信息抛出，不要换 IP、伪造设备或绕过风控。
- **付费内容**：无法合法获取的付费或会员内容，直接抛出错误说明原因。

## 测试

```bash
node tool/platform_harness/run.mjs my-audio.js init
node tool/platform_harness/run.mjs my-audio.js ty musicUrl '{"type":"128k","musicInfo":{"source":"ty","songmid":"<章节 id>","name":"第1集","singer":"主播"}}'
```

导入后，音频源出现在「设置 › 源管理 › 音频」中。播放对应平台的内容即可验证。
