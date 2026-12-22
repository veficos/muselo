// Muselo 均衡器脚本运行时（API v1）。
//
// 均衡器脚本调用 muselo.defineEqualizer({ options, presets, render }) 声明自己，
// 宿主随后通过 __museloEqualizerHost.describe() 读取选项与预设、通过 render(ctx) 取得滤波器链。
// render 只描述「要哪些滤波器」，真正的音频处理由播放器（mpv / FFmpeg 的滤波器）完成，脚本不接触音频数据。
;(() => {
  'use strict'
  const API_VERSION = 1

  const L = (zhCN, zhTW, enUS) => ({ 'zh-cn': zhCN, 'zh-tw': zhTW == null ? zhCN : zhTW, 'en-us': enUS == null ? zhCN : enUS })
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v))
  const num = (v, name) => {
    const n = +v
    if (typeof n !== 'number' || !isFinite(n)) throw new TypeError(`${name} must be a finite number`)
    return n
  }

  // ---------------------------------------------------------------- stages

  // 每种滤波器的参数范围；超出范围的值被收到范围内。
  const LIMITS = {
    freq: [10, 22000],
    gain: [-24, 24],
    q: [0.05, 20],
    preamp: [-30, 12],
  }
  const MAX_STAGES = 32
  const FILTER_TYPES = ['peaking', 'lowshelf', 'highshelf', 'lowpass', 'highpass']
  const STAGE_TYPES = [...FILTER_TYPES, 'crossfeed', 'stereo', 'exciter']

  const filter = (type, freq, gain, q) => ({ type, freq, gain, q })
  const stages = Object.freeze({
    /** 峰值滤波器（参量均衡的一段）：在 freq 附近提升或衰减 gain dB，q 越大越窄。 */
    peaking: (freq, gain, q = 1.41) => filter('peaking', freq, gain, q),
    /** 低频搁架：freq 以下整体提升或衰减。 */
    lowshelf: (freq, gain, q = 0.707) => filter('lowshelf', freq, gain, q),
    /** 高频搁架：freq 以上整体提升或衰减。 */
    highshelf: (freq, gain, q = 0.707) => filter('highshelf', freq, gain, q),
    /** 低通：滤掉 freq 以上。 */
    lowpass: (freq, q = 0.707) => ({ type: 'lowpass', freq, q }),
    /** 高通：滤掉 freq 以下（例如去掉耳机放不出的超低频，给低频增益留出余量）。 */
    highpass: (freq, q = 0.707) => ({ type: 'highpass', freq, q }),
    /** 耳机串扰（crossfeed）：把一部分左右声道互相混合，减轻耳机听硬声像时的疲劳感。strength 0–1。 */
    crossfeed: (strength = 0.3, range = 0.5) => ({ type: 'crossfeed', strength, range }),
    /** 立体声宽度：1 不变，小于 1 变窄（0 为单声道），大于 1 变宽，最大 3。 */
    stereo: width => ({ type: 'stereo', width }),
    /** 高频激励：补回压缩音频损失的细节感。amount 0–5。 */
    exciter: amount => ({ type: 'exciter', amount }),
  })

  function normalizeStage(s, i) {
    if (!s || typeof s !== 'object') throw new TypeError(`stages[${i}] must be an object`)
    if (!STAGE_TYPES.includes(s.type)) throw new TypeError(`stages[${i}].type must be one of ${STAGE_TYPES.join('/')}`)
    switch (s.type) {
      case 'peaking':
      case 'lowshelf':
      case 'highshelf':
        return {
          type: s.type,
          freq: clamp(num(s.freq, `stages[${i}].freq`), ...LIMITS.freq),
          gain: clamp(num(s.gain == null ? 0 : s.gain, `stages[${i}].gain`), ...LIMITS.gain),
          q: clamp(num(s.q == null ? (s.type === 'peaking' ? 1.41 : 0.707) : s.q, `stages[${i}].q`), ...LIMITS.q),
        }
      case 'lowpass':
      case 'highpass':
        return {
          type: s.type,
          freq: clamp(num(s.freq, `stages[${i}].freq`), ...LIMITS.freq),
          q: clamp(num(s.q == null ? 0.707 : s.q, `stages[${i}].q`), ...LIMITS.q),
        }
      case 'crossfeed':
        return {
          type: 'crossfeed',
          strength: clamp(num(s.strength == null ? 0.3 : s.strength, `stages[${i}].strength`), 0, 1),
          range: clamp(num(s.range == null ? 0.5 : s.range, `stages[${i}].range`), 0, 1),
        }
      case 'stereo':
        return { type: 'stereo', width: clamp(num(s.width == null ? 1 : s.width, `stages[${i}].width`), 0, 3) }
      case 'exciter':
        return { type: 'exciter', amount: clamp(num(s.amount == null ? 1 : s.amount, `stages[${i}].amount`), 0, 5) }
    }
  }

  // ---------------------------------------------------------------- response

  // RBJ Audio EQ Cookbook 的双二阶滤波器系数，与 FFmpeg 的 equalizer / lowshelf / highshelf /
  // lowpass / highpass（width_type=q）一致；用于估算频响与自动前级增益。
  const SAMPLE_RATE = 48000
  function coefficients(s) {
    const w0 = (2 * Math.PI * Math.min(s.freq, SAMPLE_RATE * 0.49)) / SAMPLE_RATE
    const cos = Math.cos(w0)
    const alpha = Math.sin(w0) / (2 * s.q)
    const A = Math.pow(10, (s.gain || 0) / 40)
    switch (s.type) {
      case 'peaking':
        return [1 + alpha * A, -2 * cos, 1 - alpha * A, 1 + alpha / A, -2 * cos, 1 - alpha / A]
      case 'lowshelf': {
        const k = 2 * Math.sqrt(A) * alpha
        return [
          A * (A + 1 - (A - 1) * cos + k), 2 * A * (A - 1 - (A + 1) * cos), A * (A + 1 - (A - 1) * cos - k),
          A + 1 + (A - 1) * cos + k, -2 * (A - 1 + (A + 1) * cos), A + 1 + (A - 1) * cos - k,
        ]
      }
      case 'highshelf': {
        const k = 2 * Math.sqrt(A) * alpha
        return [
          A * (A + 1 + (A - 1) * cos + k), -2 * A * (A - 1 + (A + 1) * cos), A * (A + 1 + (A - 1) * cos - k),
          A + 1 - (A - 1) * cos + k, 2 * (A - 1 - (A + 1) * cos), A + 1 - (A - 1) * cos - k,
        ]
      }
      case 'lowpass':
        return [(1 - cos) / 2, 1 - cos, (1 - cos) / 2, 1 + alpha, -2 * cos, 1 - alpha]
      case 'highpass':
        return [(1 + cos) / 2, -(1 + cos), (1 + cos) / 2, 1 + alpha, -2 * cos, 1 - alpha]
    }
    return null
  }

  function magnitudeDb(c, freq) {
    const w = (2 * Math.PI * freq) / SAMPLE_RATE
    const c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w)
    const nr = c[0] + c[1] * c1 + c[2] * c2, ni = -(c[1] * s1 + c[2] * s2)
    const dr = c[3] + c[4] * c1 + c[5] * c2, di = -(c[4] * s1 + c[5] * s2)
    return 10 * Math.log10((nr * nr + ni * ni) / (dr * dr + di * di))
  }

  /** 滤波器链在 [freqs] 各频率上的总增益（dB，不含前级增益）。 */
  function response(list, freqs) {
    const cs = list.map(s => (FILTER_TYPES.includes(s.type) ? coefficients(normalizeStage(s, 0)) : null)).filter(Boolean)
    return freqs.map(f => cs.reduce((sum, c) => sum + magnitudeDb(c, f), 0))
  }

  const GRID = Array.from({ length: 121 }, (_, i) => 20 * Math.pow(1000, i / 120))

  /**
   * 自动前级增益（负数或 0）：抵消最高提升的一半。全部抵消时被提升的频段只是回到原来的响度、其余频段变小，
   * 听起来像「音量变小了」而不是「低音变多了」；剩下的一半余量由链路末端的限幅器兜住，不会削波。
   */
  const autoPreamp = list => -Math.max(0, ...response(list, GRID)) / 2

  // ---------------------------------------------------------------- helpers

  /** 常用的 10 段图示均衡频点（与多数播放器、SoundMax 相同）。 */
  const BANDS_10 = Object.freeze([32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000])

  const freqLabel = f => (f >= 1000 ? `${+(f / 1000).toFixed(f % 1000 ? 1 : 0)}K` : `${f}`)

  /**
   * 为每个频点生成一个滑杆选项（显示为竖向推子），键名为 `${prefix}${i}`。
   * 在 render 里用 graphic.stages(ctx.options) 把它们转成峰值滤波器。
   */
  function graphic(freqs = BANDS_10, { prefix = 'band', min = -12, max = 12, step = 0.5, q = 1.41, section = 'bands' } = {}) {
    const list = freqs.map(f => num(f, 'freq'))
    const options = list.map((f, i) => ({
      type: 'slider',
      key: `${prefix}${i}`,
      section,
      band: true,
      label: freqLabel(f),
      min,
      max,
      step,
      unit: 'dB',
      default: 0,
    }))
    return Object.freeze({
      freqs: list,
      options,
      /** 按选项值生成峰值滤波器（0 dB 的段省略）。 */
      stages: values => list.map((f, i) => stages.peaking(f, +values[`${prefix}${i}`] || 0, q)).filter(s => s.gain !== 0),
      /** 把一组增益（与频点一一对应）转成选项值，用于预设。 */
      values: gains => Object.fromEntries(list.map((_, i) => [`${prefix}${i}`, +gains[i] || 0])),
    })
  }

  // ---------------------------------------------------------------- definition

  let definition = null
  const OPTION_TYPES = ['switch', 'select', 'slider']

  function normalizeOption(o, i) {
    if (!o || typeof o !== 'object') throw new TypeError(`options[${i}] must be an object`)
    const key = String(o.key || '')
    if (!/^[A-Za-z_][\w-]{0,63}$/.test(key)) throw new TypeError(`options[${i}].key is invalid`)
    if (!OPTION_TYPES.includes(o.type)) throw new TypeError(`options[${i}].type must be one of ${OPTION_TYPES.join('/')}`)
    const out = { type: o.type, key, label: o.label == null ? key : o.label }
    if (o.description != null) out.description = o.description
    if (o.section != null) out.section = String(o.section)
    switch (o.type) {
      case 'switch':
        out.default = !!o.default
        break
      case 'select': {
        const items = Array.isArray(o.items) ? o.items : []
        if (!items.length) throw new TypeError(`options[${i}].items is empty`)
        out.items = items.map(it => (typeof it === 'object' && it ? { value: String(it.value), label: it.label == null ? String(it.value) : it.label } : { value: String(it), label: String(it) }))
        out.default = out.items.some(it => it.value === String(o.default)) ? String(o.default) : out.items[0].value
        break
      }
      case 'slider': {
        const min = +o.min || 0
        const max = o.max == null ? 1 : +o.max
        if (!(max > min)) throw new TypeError(`options[${i}] max must be greater than min`)
        out.min = min
        out.max = max
        if (o.step != null && +o.step > 0) out.step = +o.step
        if (o.unit != null) out.unit = String(o.unit)
        if (o.format != null) out.format = String(o.format)
        if (o.band) out.band = true
        out.default = clamp(o.default == null ? min : +o.default, min, max)
        break
      }
    }
    return out
  }

  function defineEqualizer(def) {
    if (definition) throw new Error('defineEqualizer can only be called once')
    if (!def || typeof def.render !== 'function') throw new TypeError('defineEqualizer requires a render(ctx) function')
    const opts = (Array.isArray(def.options) ? def.options : []).flat().map(normalizeOption)
    const seen = new Set()
    for (const o of opts) {
      if (seen.has(o.key)) throw new TypeError(`Duplicate option key: ${o.key}`)
      seen.add(o.key)
    }
    const presets = (Array.isArray(def.presets) ? def.presets : []).map((p, i) => {
      if (!p || typeof p !== 'object' || p.values == null || typeof p.values !== 'object') throw new TypeError(`presets[${i}] needs name and values`)
      return { name: p.name == null ? `#${i + 1}` : p.name, values: resolveOptions(opts, p.values, false) }
    })
    definition = { options: opts, presets, render: def.render }
  }

  /** 把用户值校正为合法值；非法或缺失时用默认值（[fill] 为 false 时缺失的键不补）。 */
  function resolveOptions(opts, values, fill = true) {
    const out = {}
    const v = values && typeof values === 'object' ? values : {}
    for (const o of opts) {
      const x = v[o.key]
      if (x === undefined && !fill) continue
      switch (o.type) {
        case 'switch':
          out[o.key] = typeof x === 'boolean' ? x : o.default
          break
        case 'select':
          out[o.key] = o.items.some(it => it.value === x) ? x : o.default
          break
        case 'slider':
          out[o.key] = typeof x === 'number' && isFinite(x) ? clamp(x, o.min, o.max) : o.default
          break
      }
    }
    return Object.freeze(out)
  }

  function normalizeOutput(out) {
    if (!out || typeof out !== 'object') throw new TypeError('render must return an object')
    const raw = Array.isArray(out.stages) ? out.stages : []
    if (raw.length > MAX_STAGES) throw new TypeError(`render returned more than ${MAX_STAGES} stages`)
    const list = raw.map(normalizeStage)
    const preamp = out.preamp == null || out.preamp === 'auto' ? autoPreamp(list) : clamp(num(out.preamp, 'preamp'), ...LIMITS.preamp)
    return { apiVersion: API_VERSION, preamp: Math.round(preamp * 100) / 100, stages: list }
  }

  const host = Object.freeze({
    describe() {
      if (!definition) throw new Error('The script did not call muselo.defineEqualizer()')
      return JSON.stringify({ apiVersion: API_VERSION, options: definition.options, presets: definition.presets })
    },
    render(ctxJson) {
      if (!definition) throw new Error('The script did not call muselo.defineEqualizer()')
      const raw = JSON.parse(ctxJson)
      const ctx = Object.freeze({
        options: resolveOptions(definition.options, raw.options),
        platform: String(raw.platform || ''),
        locale: String(raw.locale || ''),
        apiVersion: API_VERSION,
      })
      return JSON.stringify(normalizeOutput(definition.render(ctx)))
    },
  })

  Object.defineProperty(globalThis, '__museloEqualizerHost', { value: host })
  Object.defineProperty(globalThis, 'muselo', {
    value: Object.freeze({
      apiVersion: API_VERSION,
      defineEqualizer,
      L,
      eq: Object.freeze({ ...stages, graphic, BANDS_10, response, autoPreamp, freqLabel, limits: LIMITS }),
    }),
  })
})()
