# Source script runtime

[简体中文](../source-runtime.md) | English

Online music in Muselo comes from three kinds of JavaScript scripts. They share the same runtime and script format:

| Kind | Header | What it does | How it runs | Guide |
| --- | --- | --- | --- | --- |
| Music source | No `@type`, or `@type music` | Playback links for Kuwo, Kugou, QQ Music, NetEase Cloud Music and Migu (and local songs) | Only the one the user picked runs at a time | [music-source.md](./music-source.md) |
| Audio source | `@type audio` | Playback links for Bilibili, TingYou FM, Bilibili Audiobooks, YueTing, Qingting FM and Kids Stories | All run at the same time | [audio-source.md](./audio-source.md) |
| Platform source | `@type platform` | Search, playlists, charts, comments, singers, albums, lyrics and cover art | All run at the same time | [platform-source.md](./platform-source.md) |

This page covers what the three kinds have in common: the script header, the available APIs, limits, debugging and publishing.

## Script header

A script must start with a `/* */` block comment, or it can't be imported. Put one `@field value` on each line:

```js
/**
 * @name Example music source
 * @description A music source for demonstration
 * @version 1.0.0
 * @author Your name
 * @homepage https://example.com
 * @type music
 */
```

| Field | Max length | Description |
| --- | --- | --- |
| `@name` | 24 | The source's name. If missing, the file name or import time is used instead |
| `@description` | 36 | A short description |
| `@version` | 36 | Version number, shown in the source manager and in source repository update notices |
| `@author` | 56 | Author |
| `@homepage` | 1024 | Home page URL |
| `@type` | 16 | `audio` for an audio source, `platform` for a platform source. Anything else, or no value, means a music source |

Text longer than the maximum is cut off and `...` is added to the end.

The kind always follows `@type`, not where you imported the script: a script with `@type platform` imported from the Music tab still becomes a platform source. Only when a script has no `@type` does the import tab or the folder it sits in decide its kind.

## Basic structure

A script does two things: registers a request handler with `on`, and tells the app what it supports with `send`.

```js
const { EVENT_NAMES, request, on, send, utils } = globalThis.muselo ?? globalThis.lx

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  // Return a result based on source (platform id) and action; throw an error to fail
})

send(EVENT_NAMES.inited, {
  sources: {
    // platform id: declaration, which differs by kind of source
  },
})
```

- The handler must return a Promise (an `async` function does). The return value goes to the app, and the message of a thrown error is shown to the user or written to the log.
- `inited` can be sent only once. Any error before it is sent counts as a failed initialization.
- The test tool fails a script that hasn't sent `inited` within 30 seconds of loading. Avoid waiting on network requests during initialization.

`globalThis.lx` and `globalThis.muselo` are the same object. Scripts written for LX Music custom sources (using `globalThis.lx`) run without changes. New scripts should use `globalThis.muselo ?? globalThis.lx`.

## Available APIs

Scripts run in QuickJS and can use ES2020 syntax (including async/await and BigInt). There are **no** Node.js or browser APIs: `fetch`, `XMLHttpRequest`, `Buffer`, `URL`, `URLSearchParams`, `TextEncoder`, `TextDecoder`, `atob`, `btoa`, `Intl`, `require` and `import` are all unavailable. Implement what you need yourself, for example build query strings with `encodeURIComponent`.

### muselo.request

```js
const cancel = request(url, options, (err, resp, body) => {})
```

Sends an HTTP request, without cross-origin restrictions. Returns a function you can call to cancel the request.

`options` fields:

| Field | Description |
| --- | --- |
| `method` | Defaults to `get` |
| `headers` | Request headers. `Accept: application/json` and a desktop Chrome `User-Agent` are sent by default; you can override them |
| `body` | Request body. For a POST without a `Content-Type`, an object is sent as JSON; a string is sent as is, which suits APIs that sign the body |
| `form` | An object, sent as `application/x-www-form-urlencoded` for POST |
| `formData` | Sent as `multipart/form-data` for POST |
| `timeout` | Timeout in milliseconds. Default 13000, maximum 60000 |
| `binary` | When `true`, `body` is `{ type: 'Buffer', data: [bytes...] }` |

`resp` in the callback:

- `statusCode`, `statusMessage`, `headers`.
- `url`: the final address after redirects, useful for resolving share short links. Older Muselo versions don't have this field.
- `body`: already an object when it parses as JSON, otherwise a string.
  - Audio and video responses (`audio/*`, `video/*`) and responses over 8 MB are not read. `body` is an empty string, while the status code and headers are returned as usual.

On a network error or timeout, `err` is an Error. A common pattern is to wrap it in a Promise:

```js
const httpFetch = (url, options = {}) => new Promise((resolve, reject) => {
  request(url, { method: 'GET', ...options }, (err, resp) => {
    if (err) return reject(err)
    resolve(resp)
  })
})
```

### muselo.utils

| Method | Description |
| --- | --- |
| `crypto.md5(str)` | MD5 of the string's UTF-8 bytes, as hex |
| `crypto.aesEncrypt(buf, mode, key, iv)` | `mode` is `aes-128-cbc` or `aes-128-ecb`. Both apply PKCS7 padding automatically, so don't pad it yourself. Returns a `Uint8Array` |
| `crypto.rsaEncrypt(buf, publicKeyPem)` | RSA encryption with no padding (NoPadding). Returns a `Uint8Array` |
| `crypto.randomBytes(n)` | n random bytes |
| `buffer.from(input, encoding)` | Turns a string (`utf8`, `base64`, `hex`) or byte array into a `Uint8Array` |
| `buffer.bufToString(buf, format)` | Turns bytes into a string; `format` is `utf8`, `base64` or `hex` |
| `zlib.inflate(buf, mode)` | Decompresses. `mode` is `zlib` (default), `raw` or `gzip`; incomplete streams are tolerated. Returns a `Uint8Array` |
| `zlib.deflate(buf, mode)` | Compresses, same parameters |

Algorithms not listed here, such as SHA-1 or DES, have to be implemented in plain JavaScript in your script.

### Other

- `setTimeout` and `clearTimeout`.
- `muselo.currentScriptInfo`: the `name`, `description`, `version`, `author` and `homepage` from the header, plus the script text as `rawScript`.
- `muselo.version`: the API version, currently `2.0.0`. `muselo.env` is always `mobile`.
- Update notices: `send(EVENT_NAMES.updateAlert, { log, updateUrl })` shows the update notes. `log` is required, up to 1024 characters; `updateUrl` is optional and must be an http(s) URL. It can be sent only once per run, and users can turn off update notices for a source in the source manager.

## Limits

- `eval` and `new Function` are disabled.
- The app's preload script runs in the same environment as yours. For safety, built-in objects and properties on `globalThis` are frozen: overrides like `Array.prototype.push = ...` have no effect, but adding new properties such as `Array.prototype.myPush = ...` works.
- A single string passed to `utils` can't exceed 1 MB (1,048,576 characters), and one exchange with the app can't exceed 8 MB.
- Playback and cover links must start with `http://` or `https://` and be at most 2048 characters long.
- Very long concatenated strings are converted to plain strings before reaching native methods, so you don't need to handle them specially.

## Debugging

Turn on **Settings › About › Diagnostics › Record All Logs**, and script errors and platform source failures are written to the log, which you can view in the same place.

On a computer, you can run scripts with the test tool in this repository. It loads the app's real preload script in a Node sandbox, so the environment matches the app:

```bash
# Initialize only, to see what the script declares
node tool/platform_harness/run.mjs path/to/script.js init

# Send one request: <platform id> <action> '<info as JSON>'
node tool/platform_harness/run.mjs path/to/script.js kw musicUrl '{"type":"128k","musicInfo":{"songmid":"123456","name":"Song","singer":"Singer"}}'

# Send several requests at once
node tool/platform_harness/run.mjs path/to/script.js batch '[["kw","search.hot",{}],["kw","leaderboard.boards",{}]]' --compact
```

The output is JSON with the results, timings and the script's `console` logs.

## Installing and publishing

- **A single script**: import it from a file or link in **Settings › Sources**.
- **Plugin folders**: put `.js` files in `Plugins/music-source`, `Plugins/audio-source` or `Plugins/platform-source`. The app adds or removes the matching sources automatically and rereads a file after you change it. Where `Plugins` is:
  - Windows and Linux: the folder the program is in.
  - Android: `Android/data/<package name>/files/Plugins`.
  - iOS: the Muselo folder in the Files app.
  - macOS: the application support folder.
- **Source repository**: put your scripts in a public Git repository. Users add the repository URL in the source manager to subscribe to all of its scripts at once, and updates are checked automatically every 12 hours. Repository layouts:
  - By kind: `<kind>/<folder>/latest.js`, where kind is `music`, `audio`, `platform`, `theme` or `equalizer`.
  - Flat: `<folder>/latest.js`; each script's `@type` decides its kind.
  - The official [muselo-source](https://gitee.com/veficos/muselo-source) repository uses the by-kind layout and is a good reference.

Only use public APIs you are allowed to access, respect each site's rate limits, don't fake device information or get around risk controls, and don't put private accounts or keys in your scripts.
