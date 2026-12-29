# 源脚本运行环境

简体中文 | [English](./en/source-runtime.md)

Muselo 的在线音乐靠三类 JavaScript 脚本提供，它们共用同一套运行环境和脚本格式：

| 种类 | 脚本头 | 负责什么 | 运行方式 | 编写说明 |
| --- | --- | --- | --- | --- |
| 音乐源 | 不写 `@type`，或 `@type music` | 酷我、酷狗、QQ音乐、网易云、咪咕（以及本地歌曲）的播放链接 | 同一时间只运行用户选中的一个 | [music-source.md](./music-source.md) |
| 音频源 | `@type audio` | 哔哩哔哩、听友FM、B站听书、悦听、蜻蜓FM、儿童的播放链接 | 全部同时运行 | [audio-source.md](./audio-source.md) |
| 平台源 | `@type platform` | 搜索、歌单、排行榜、评论、歌手、专辑、歌词、封面 | 全部同时运行 | [platform-source.md](./platform-source.md) |

本文介绍三类脚本共同的部分：脚本头、可用的 API、限制、调试和发布。

## 脚本头

脚本必须以 `/* */` 块注释开头，否则无法导入。每行写一个 `@字段 值`：

```js
/**
 * @name 示例音乐源
 * @description 演示用的音乐源
 * @version 1.0.0
 * @author 你的名字
 * @homepage https://example.com
 * @type music
 */
```

| 字段 | 最大长度 | 说明 |
| --- | --- | --- |
| `@name` | 24 | 源的名字。不写时用文件名或导入时间代替 |
| `@description` | 36 | 简介 |
| `@version` | 36 | 版本号，源管理和源仓库的更新提示会显示它 |
| `@author` | 56 | 作者 |
| `@homepage` | 1024 | 主页地址 |
| `@type` | 16 | `audio` 表示音频源，`platform` 表示平台源，不写或写其他值都按音乐源处理 |

超过最大长度的部分会被截断，并在末尾加上 `...`。

导入时以 `@type` 为准，与导入入口无关：在「音乐」页导入一个 `@type platform` 的脚本，它也会归入平台源。只有脚本没写 `@type` 时，才按导入入口或所在文件夹决定种类。

## 基本结构

脚本只做两件事：用 `on` 注册请求处理函数，用 `send` 告诉应用自己支持什么。

```js
const { EVENT_NAMES, request, on, send, utils } = globalThis.muselo ?? globalThis.lx

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  // 按 source（平台 id）和 action（操作）返回结果；抛出错误表示失败
})

send(EVENT_NAMES.inited, {
  sources: {
    // 平台 id: 声明，内容因源的种类而不同
  },
})
```

- 处理函数必须返回 Promise（写成 `async` 函数即可）。返回值会交给应用，抛出的错误信息会显示给用户或写进日志。
- `inited` 只能发送一次。发送前脚本出现任何错误，都视为初始化失败。
- 脚本加载 30 秒内还没发送 `inited` 的，测试工具会判为失败。初始化时尽量不要等网络请求。

`globalThis.lx` 和 `globalThis.muselo` 是同一个对象。按洛雪音乐自定义源写法（`globalThis.lx`）写的脚本不用改就能运行，新脚本建议写成 `globalThis.muselo ?? globalThis.lx`。

## 可用的 API

脚本运行在 QuickJS 里，可以用 ES2020 语法（含 async/await、BigInt）。**没有** Node.js 和浏览器的 API：`fetch`、`XMLHttpRequest`、`Buffer`、`URL`、`URLSearchParams`、`TextEncoder`、`TextDecoder`、`atob`、`btoa`、`Intl`、`require`、`import` 都不能用。需要时自己实现，例如查询串用 `encodeURIComponent` 拼接。

### muselo.request

```js
const cancel = request(url, options, (err, resp, body) => {})
```

发送 HTTP 请求，不受跨域限制。返回一个函数，调用它可以取消请求。

`options` 可用的字段：

| 字段 | 说明 |
| --- | --- |
| `method` | 默认 `get` |
| `headers` | 请求头。默认带 `Accept: application/json` 和桌面 Chrome 的 `User-Agent`，可以覆盖 |
| `body` | 请求正文。POST 时如果没有指定 `Content-Type`，对象会按 JSON 发送；字符串原样发送，适合需要对正文签名的接口 |
| `form` | 对象，POST 时按 `application/x-www-form-urlencoded` 发送 |
| `formData` | POST 时按 `multipart/form-data` 发送 |
| `timeout` | 超时时间（毫秒），默认 13000，最长 60000 |
| `binary` | 为 `true` 时，`body` 是 `{ type: 'Buffer', data: [字节...] }` |

回调里的 `resp`：

- `statusCode`、`statusMessage`、`headers`。
- `url`：跟随重定向之后的最终地址，可以用来解析分享短链接。旧版本的 Muselo 没有这个字段。
- `body`：能解析成 JSON 时已经是对象，否则是字符串。
  - 音视频类型（`audio/*`、`video/*`）或超过 8 MB 的响应不读正文，`body` 为空字符串，状态码和响应头照常返回。

网络错误或超时时，`err` 是一个 Error。常见的做法是包成 Promise：

```js
const httpFetch = (url, options = {}) => new Promise((resolve, reject) => {
  request(url, { method: 'GET', ...options }, (err, resp) => {
    if (err) return reject(err)
    resolve(resp)
  })
})
```

### muselo.utils

| 方法 | 说明 |
| --- | --- |
| `crypto.md5(str)` | 字符串按 UTF-8 编码后的 MD5，返回十六进制 |
| `crypto.aesEncrypt(buf, mode, key, iv)` | `mode` 为 `aes-128-cbc` 或 `aes-128-ecb`，两种都会自动做 PKCS7 填充，不要自己再补位。返回 `Uint8Array` |
| `crypto.rsaEncrypt(buf, publicKeyPem)` | RSA 加密，不填充（NoPadding）。返回 `Uint8Array` |
| `crypto.randomBytes(n)` | n 个随机字节 |
| `buffer.from(input, encoding)` | 字符串（`utf8`、`base64`、`hex`）或字节数组转成 `Uint8Array` |
| `buffer.bufToString(buf, format)` | 字节转成字符串，`format` 为 `utf8`、`base64` 或 `hex` |
| `zlib.inflate(buf, mode)` | 解压，`mode` 为 `zlib`（默认）、`raw` 或 `gzip`，能容忍不完整的压缩流。返回 `Uint8Array` |
| `zlib.deflate(buf, mode)` | 压缩，参数同上 |

SHA-1、DES 等这里没有的算法，需要在脚本里用纯 JavaScript 实现。

### 其他

- `setTimeout`、`clearTimeout`。
- `muselo.currentScriptInfo`：脚本头解析出的 `name`、`description`、`version`、`author`、`homepage`，以及脚本原文 `rawScript`。
- `muselo.version`：API 版本，目前为 `2.0.0`。`muselo.env` 固定为 `mobile`。
- 更新提示：`send(EVENT_NAMES.updateAlert, { log, updateUrl })` 会弹出更新说明。`log` 必填，最多 1024 字；`updateUrl` 可选，必须是 http(s) 地址。每次运行只能发送一次，用户也可以在源管理里关掉某个源的更新提示。

## 限制

- `eval` 和 `new Function` 被禁用。
- 应用的预加载脚本和你的脚本运行在同一个环境里。为了安全，`globalThis` 上的内置对象和属性都被冻结：`Array.prototype.push = ...` 这样的改写无效，但可以新增属性，比如 `Array.prototype.myPush = ...`。
- 传给 `utils` 的单个字符串不能超过 1 MB（1,048,576 个字符），一次与应用交换的数据不能超过 8 MB。
- 播放链接和封面链接必须是 `http://` 或 `https://` 开头，长度不超过 2048。
- 拼接出的超长字符串会自动转成普通字符串再交给原生方法，不需要特别处理。

## 调试

在「设置 › 关于 › 诊断」打开「记录所有日志」后，脚本的错误和平台源的失败信息会写进日志，可以在同一处查看。

在电脑上可以用仓库里的测试工具运行脚本。它在 Node 的沙箱里加载应用真实的预加载脚本，环境与应用一致：

```bash
# 只初始化，查看脚本声明了什么
node tool/platform_harness/run.mjs path/to/script.js init

# 发起一次请求：<平台 id> <action> '<info 的 JSON>'
node tool/platform_harness/run.mjs path/to/script.js kw musicUrl '{"type":"128k","musicInfo":{"songmid":"123456","name":"歌名","singer":"歌手"}}'

# 一次发起多个请求
node tool/platform_harness/run.mjs path/to/script.js batch '[["kw","search.hot",{}],["kw","leaderboard.boards",{}]]' --compact
```

输出是 JSON，包含结果、耗时和脚本的 `console` 日志。

## 安装与发布

- **单个脚本**：在「设置 › 源管理」中从文件或链接导入。
- **插件文件夹**：把 `.js` 文件放进 `Plugins/music-source`、`Plugins/audio-source` 或 `Plugins/platform-source`，应用会自动加入或移除对应的源，修改文件后也会重新读取。`Plugins` 的位置：
  - Windows 和 Linux：程序所在目录。
  - Android：`Android/data/<包名>/files/Plugins`。
  - iOS：「文件」App 里的「Muselo」。
  - macOS：应用支持目录。
- **源仓库**：把脚本放进公开的 Git 仓库，用户在源管理里添加仓库地址，就能一次订阅全部脚本，之后每 12 小时自动检查更新。仓库布局：
  - 分类布局：`<种类>/<目录>/latest.js`，种类是 `music`、`audio`、`platform`、`theme`、`equalizer`。
  - 平铺布局：`<目录>/latest.js`，种类看各脚本的 `@type`。
  - 官方仓库 [muselo-source](https://gitee.com/veficos/muselo-source) 使用分类布局，可以参考。

请只使用公开、允许访问的接口，遵守站点的频率限制，不要伪造设备信息或绕过风控，也不要在脚本里写入私人账号、密钥。
