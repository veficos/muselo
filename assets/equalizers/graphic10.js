/**
 * @name 10 段均衡器
 * @name:zh-tw 10 段等化器
 * @name:en-us 10-Band Equalizer
 * @id graphic10
 * @version 1.0.0
 * @author Muselo
 * @description 32 Hz – 16 kHz 十个频段，每段 ±12 dB，附常用预设
 * @description:zh-tw 32 Hz – 16 kHz 十個頻段，每段 ±12 dB，附常用預設
 * @description:en-us Ten bands from 32 Hz to 16 kHz, ±12 dB each, with common presets
 */
// 频点、Q 值与预设参考 SoundMax（MIT License, Copyright (c) 2024 Craig）的 10 段参量均衡。
const { L, eq } = muselo
const bands = eq.graphic(eq.BANDS_10, { q: 1.4 })

const PRESETS = [
  [L('平直', '平直', 'Flat'), [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]],
  [L('低音增强', '低音增強', 'Bass Boost'), [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]],
  [L('高音增强', '高音增強', 'Treble Boost'), [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]],
  [L('人声', '人聲', 'Vocal'), [-2, -1, 0, 2, 4, 4, 3, 2, 0, -1]],
  [L('摇滚', '搖滾', 'Rock'), [5, 4, 2, 0, -1, 0, 2, 4, 5, 5]],
  [L('电子', '電子', 'Electronic'), [5, 4, 2, 0, -2, -2, 0, 2, 4, 5]],
  [L('原声', '原聲', 'Acoustic'), [3, 2, 1, 1, 2, 2, 2, 3, 3, 2]],
]

muselo.defineEqualizer({
  options: bands.options,
  presets: PRESETS.map(([name, gains]) => ({ name, values: bands.values(gains) })),
  render(ctx) {
    // preamp 'auto'：按频响最高点把前级增益降低一半，余量由末端限幅器兜住。
    return { preamp: 'auto', stages: bands.stages(ctx.options) }
  },
})
