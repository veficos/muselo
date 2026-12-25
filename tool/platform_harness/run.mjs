#!/usr/bin/env node
// 在 Node 中以 Muselo 的方式运行自定义源脚本（音乐源 / 音频源 / 平台源），供开发和测试脚本使用。
//
// 脚本运行在只有标准 ECMAScript 内置对象的 vm 沙箱里（没有 Buffer、URL、TextDecoder、fetch、atob、Intl），
// 与应用内的 QuickJS 环境保持一致。muselo.request / utils 等 API 直接加载真实的 assets/script/user-api-preload.js，
// 只有底层原生函数（网络请求、base64、md5、aes、rsa、zlib）在这里用 Node 实现，语义与应用一致。
//
// 用法：
//   node tool/platform_harness/run.mjs <script.js> init
//   node tool/platform_harness/run.mjs <script.js> <source> <action> '<info JSON>'
//   node tool/platform_harness/run.mjs <script.js> batch '<[[source, action, info], ...] JSON>'
// 结果以 JSON 输出，加 `--compact` 输出单行；失败时退出码为 1。
import vm from 'node:vm'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import zlib from 'node:zlib'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
const preloadPath = path.resolve(here, '../../assets/script/user-api-preload.js')
// 脚本请求未指定 User-Agent 时使用的默认值，与应用一致。
const SCRIPT_UA = 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36'

const args = process.argv.slice(2)
const compact = args.includes('--compact')
const positional = args.filter((a) => a !== '--compact')
const [scriptPath, ...cmd] = positional
if (!scriptPath || cmd.length === 0) {
  console.error('usage: run.mjs <script.js> init | <source> <action> <infoJSON> | batch <JSON>')
  process.exit(2)
}

// 必须同步写 stdout：异步写入时紧随其后的 process.exit 会截断管道里的大段输出。
const out = (v) => fs.writeSync(1, JSON.stringify(v, null, compact ? 0 : 2) + '\n')

const rawScript = fs.readFileSync(scriptPath, 'utf8')
// 只解析脚本开头 2 KB 内的 `* @key value` 头部注释。
const header = {}
for (const m of rawScript.slice(0, 2048).matchAll(/^\s*\*\s*@(\w+)\s+(.*)$/gm)) header[m[1]] = m[2].trim()

// 交给 preload 的随机 key；原生入口与 JS 入口只接受携带这个 key 的调用。
const key = crypto.randomUUID()
const context = vm.createContext({})
// 删掉 QuickJS 里不存在的全局对象，避免脚本在这里能跑、到应用里却失败。
vm.runInContext('delete globalThis.Intl; delete globalThis.WebAssembly; delete globalThis.SharedArrayBuffer; delete globalThis.Atomics', context)

const logs = []
context.console = {
  log: (...a) => logs.push(['log', a.map(String).join(' ')]),
  info: (...a) => logs.push(['info', a.map(String).join(' ')]),
  warn: (...a) => logs.push(['warn', a.map(String).join(' ')]),
  error: (...a) => logs.push(['error', a.map(String).join(' ')]),
  group: () => {}, groupEnd: () => {},
}

let entry = null
const callJS = (action, data) => {
  entry ??= vm.runInContext('globalThis.__muselo_native__', context)
  return entry(key, action, data === undefined ? null : JSON.stringify(data))
}

let initInfo = null
let initResolve
const initPromise = new Promise((r) => { initResolve = r })
const pending = new Map()
const httpAborts = new Map()

// 与原生实现一致：字节数组以有符号 int8 的 JSON 数组字符串返回。
const toSigned = (bytes) => '[' + Array.from(bytes, (b) => (b > 127 ? b - 256 : b)).join(',') + ']'

// 执行脚本发起的 HTTP 请求，模拟应用的默认值：超时 13s、POST 时根据 form 或 body 推断 Content-Type。
// 音视频响应不读取正文（只关心状态与头），binary 请求按 Buffer JSON 形态返回字节。
async function doRequest(requestKey, url, options) {
  const opts = { ...options }
  const timeout = typeof opts.timeout === 'number' ? opts.timeout : 13000
  const method = (opts.method ?? 'get').toUpperCase()
  const headers = { Accept: 'application/json', ...(opts.headers ?? {}) }
  let body = opts.body
  if (method === 'POST' && !headers['Content-Type'] && !headers['content-type']) {
    if (opts.form) {
      headers['Content-Type'] = 'application/x-www-form-urlencoded'
      body = new URLSearchParams(opts.form).toString()
    } else if (opts.formData) {
      throw new Error('formData is not supported by the harness')
    } else {
      headers['Content-Type'] = 'application/json'
    }
  }
  if ((headers['Content-Type'] ?? headers['content-type']) === 'application/json' && body && typeof body !== 'string') body = JSON.stringify(body)
  const finalHeaders = { 'User-Agent': SCRIPT_UA, ...headers }
  const controller = new AbortController()
  httpAborts.set(requestKey, controller)
  const timer = setTimeout(() => controller.abort(), timeout)
  try {
    const resp = await fetch(url, { method, headers: finalHeaders, body: method === 'GET' ? undefined : body, signal: controller.signal, redirect: 'follow' })
    const respHeaders = {}
    resp.headers.forEach((v, k) => { respHeaders[k] = v })
    let respBody
    const type = (respHeaders['content-type'] ?? '').toLowerCase()
    if (opts.binary === true) {
      respBody = { type: 'Buffer', data: Array.from(new Uint8Array(await resp.arrayBuffer())) }
    } else if (type.startsWith('audio/') || type.startsWith('video/')) {
      respBody = ''
      resp.body?.cancel()
    } else {
      respBody = await resp.text()
      try { respBody = JSON.parse(respBody) } catch (_) {}
    }
    return { headers: respHeaders, body: respBody, statusCode: resp.status, statusMessage: resp.statusText, url: resp.url, ok: resp.ok }
  } finally {
    clearTimeout(timer)
    httpAborts.delete(requestKey)
  }
}

// 注入沙箱的原生函数，名称与参数约定必须与应用端的 QuickJS 绑定一致。
const natives = {
  __muselo_native_call__(k, action, data) {
    if (k !== key) return
    const payload = data == null ? null : JSON.parse(data)
    switch (action) {
      case 'init':
        initInfo = payload
        initResolve(payload)
        break
      case 'request': {
        const { requestKey, url, options } = payload
        doRequest(requestKey, url, options).then(
          (response) => callJS('response', { requestKey, error: null, response }),
          (err) => callJS('response', { requestKey, error: err.name === 'AbortError' ? 'timeout' : err.message, response: null }),
        )
        break
      }
      case 'cancelRequest':
        httpAborts.get(payload)?.abort()
        break
      case 'response': {
        const p = pending.get(payload.requestKey)
        if (p) { pending.delete(payload.requestKey); p(payload) }
        break
      }
      case 'showUpdateAlert':
        logs.push(['updateAlert', JSON.stringify(payload)])
        break
    }
  },
  __muselo_native_call__set_timeout(id, delay) {
    setTimeout(() => callJS('__set_timeout__', id), Math.max(0, delay))
  },
  __muselo_native_call__utils_str2b64: (s) => Buffer.from(s, 'utf8').toString('base64'),
  __muselo_native_call__utils_b642buf: (b64) => toSigned(Buffer.from(b64, 'base64')),
  __muselo_native_call__utils_str2md5: (s) => crypto.createHash('md5').update(decodeURIComponent(s.replace(/\+/g, ' ')), 'utf8').digest('hex'),
  __muselo_native_call__utils_aes_encrypt(dataB64, keyB64, ivB64, mode) {
    try {
      const data = Buffer.from(dataB64, 'base64')
      const k = Buffer.from(keyB64, 'base64')
      let cipher
      if (mode === 'AES/CBC/PKCS7Padding') cipher = crypto.createCipheriv('aes-128-cbc', k, Buffer.from(ivB64, 'base64'))
      // 与应用一致：模式 'AES' 表示 AES/ECB/PKCS5Padding（沿用 LX 的原生约定），由 cipher 自动补位。
      else cipher = crypto.createCipheriv('aes-128-ecb', k, null)
      return Buffer.concat([cipher.update(data), cipher.final()]).toString('base64')
    } catch (_) { return '' }
  },
  __muselo_native_call__utils_rsa_encrypt(dataB64, keyB64) {
    try {
      const pub = crypto.createPublicKey({ key: Buffer.from(keyB64.replace(/\s/g, ''), 'base64'), format: 'der', type: 'spki' })
      const size = pub.asymmetricKeyDetails.modulusLength / 8
      let data = Buffer.from(dataB64, 'base64')
      if (data.length < size) data = Buffer.concat([Buffer.alloc(size - data.length), data])
      return crypto.publicEncrypt({ key: pub, padding: crypto.constants.RSA_NO_PADDING }, data).toString('base64')
    } catch (_) { return '' }
  },
  __muselo_native_call__utils_inflate(dataB64, mode) {
    try {
      const data = Buffer.from(dataB64, 'base64')
      const fn = mode === 'raw' ? zlib.inflateRawSync : mode === 'gzip' ? zlib.gunzipSync : zlib.inflateSync
      return fn(data, { finishFlush: zlib.constants.Z_SYNC_FLUSH }).toString('base64')
    } catch (_) { return '' }
  },
  __muselo_native_call__utils_deflate(dataB64, mode) {
    try {
      const data = Buffer.from(dataB64, 'base64')
      const fn = mode === 'raw' ? zlib.deflateRawSync : mode === 'gzip' ? zlib.gzipSync : zlib.deflateSync
      return fn(data).toString('base64')
    } catch (_) { return '' }
  },
}
for (const [name, fn] of Object.entries(natives)) context[name] = fn

vm.runInContext(fs.readFileSync(preloadPath, 'utf8'), context, { filename: 'user-api-preload.js' })
vm.runInContext('globalThis.muselo_setup', context)(key, 'harness', header.name ?? 'Unknown', header.description ?? '', header.version ?? '', header.author ?? '', header.homepage ?? '', rawScript)

let reqSeq = 0
// 向脚本发起一次 request 事件（如 musicUrl / search），返回脚本的 response 负载。
function call(source, action, info) {
  const requestKey = 'harness_' + (++reqSeq)
  return new Promise((resolve) => {
    pending.set(requestKey, resolve)
    callJS('request', { requestKey, data: { source, action, info } })
  })
}

async function main() {
  try {
    vm.runInContext(rawScript, context, { filename: path.basename(scriptPath) })
  } catch (err) {
    out({ ok: false, stage: 'load', error: String(err?.stack ?? err), logs })
    process.exit(1)
  }
  const timeout = new Promise((r) => setTimeout(() => r(null), 30000))
  const info = await Promise.race([initPromise, timeout])
  if (!info) { out({ ok: false, stage: 'init', error: 'script did not call send(inited) within 30s', logs }); process.exit(1) }
  if (!info.status) { out({ ok: false, stage: 'init', error: info.errorMessage, logs }); process.exit(1) }

  if (cmd[0] === 'init') { out({ ok: true, init: info.info, logs }); process.exit(0) }

  const jobs = cmd[0] === 'batch' ? JSON.parse(cmd[1]) : [[cmd[0], cmd[1], JSON.parse(cmd[2] ?? '{}')]]
  const results = []
  let failed = false
  for (const [source, action, actionInfo] of jobs) {
    const started = Date.now()
    const res = await Promise.race([call(source, action, actionInfo), new Promise((r) => setTimeout(() => r({ status: false, errorMessage: 'harness timeout 70s' }), 70000))])
    if (!res.status) failed = true
    results.push({ source, action, ms: Date.now() - started, ok: res.status, ...(res.status ? { data: res.result?.data } : { error: res.errorMessage }) })
  }
  out(cmd[0] === 'batch' ? { ok: !failed, results, logs } : { ...results[0], logs })
  process.exit(failed ? 1 : 0)
}
main()
