import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart'
    show
        AlimiterEffect,
        AudioEffect,
        CrossfeedEffect,
        CrystalizerEffect,
        EqualizerEffect,
        ExtrastereoEffect,
        HighpassEffect,
        HighshelfEffect,
        LowpassEffect,
        LowshelfEffect;

import '../../event/state_event.dart';
import '../../plugins/player/track_player.dart' show trackPlayer;
import '../../store/setting/state.dart';
import '../../utils/log.dart' as logger;
import '../common.dart' show updateSetting;
import 'registry.dart';

export 'registry.dart';

// 均衡器生效逻辑：按设置（player.equalizer.enable / player.equalizer.id）和所选脚本的选项渲染滤波器链，
// 转成 mpv 音效滤波器交给播放器。只改参数时 mpv 会原地更新滤波器，所以拖动推子不会断音。

/// 设置项：均衡器总开关。
const enableSettingKey = 'player.equalizer.enable';
/// 设置项：选中的均衡器脚本 id。
const idSettingKey = 'player.equalizer.id';

bool get equalizerEnabled => settingState.setting[enableSettingKey] == true;

/// 当前选中的均衡器脚本；设置里的 id 已失效（例如脚本被删除）时回退到内置均衡器。
EqualizerScript? get selectedEqualizerScript =>
    findEqualizerScript(settingState.setting[idSettingKey]?.toString()) ?? findEqualizerScript(defaultEqualizerId);

/// 当前生效或正在试听的滤波器链，关闭时为 [EqualizerChain.flat]。界面据此画频响曲线。
final currentEqualizerChain = ValueNotifier<EqualizerChain>(EqualizerChain.flat);

/// 最近一次渲染失败的原因（脚本报错），渲染成功后清空。
final equalizerError = ValueNotifier<String?>(null);

// ---- 滤波器链 → mpv 音效 ----

double _dbToLinear(double db) => math.pow(10, db / 20).toDouble();

/// 把滤波器链转成 mpv 音效滤波器，未知类型的级忽略。
///
/// 末尾总会接一个限幅器：由它施加前级增益，同时防止提升频段后削波。
@visibleForTesting
List<AudioEffect> equalizerEffects(EqualizerChain chain) {
  final out = <AudioEffect>[];
  double d(Map<String, dynamic> s, String k, double def) => (s[k] as num?)?.toDouble() ?? def;
  for (final s in chain.stages) {
    switch (s['type']) {
      case 'peaking':
        out.add(EqualizerEffect(frequency: d(s, 'freq', 1000), gain: d(s, 'gain', 0), width: d(s, 'q', 1.41)));
      case 'lowshelf':
        out.add(LowshelfEffect(frequency: d(s, 'freq', 100), gain: d(s, 'gain', 0), width: d(s, 'q', 0.707)));
      case 'highshelf':
        out.add(HighshelfEffect(frequency: d(s, 'freq', 3000), gain: d(s, 'gain', 0), width: d(s, 'q', 0.707)));
      case 'lowpass':
        out.add(LowpassEffect(frequency: d(s, 'freq', 18000), width: d(s, 'q', 0.707)));
      case 'highpass':
        out.add(HighpassEffect(frequency: d(s, 'freq', 20), width: d(s, 'q', 0.707)));
      case 'crossfeed':
        out.add(CrossfeedEffect(strength: d(s, 'strength', 0.3).clamp(0, 1), range: d(s, 'range', 0.5).clamp(0, 1)));
      case 'stereo':
        // extrastereo 的 m：1 为原样，0 为单声道，越大声场越宽
        out.add(ExtrastereoEffect(m: d(s, 'width', 1).clamp(0, 3)));
      case 'exciter':
        out.add(CrystalizerEffect(i: d(s, 'amount', 1).clamp(0, 5)));
    }
  }
  final levelIn = _dbToLinear(chain.preamp).clamp(AlimiterEffect.levelInMin, AlimiterEffect.levelInMax);
  // level=false：不做自动响度补偿，只按前级增益放大后限幅在 0 dBFS 以下
  out.add(AlimiterEffect(levelIn: levelIn, limit: 0.98, level: false));
  return out;
}

// ---- 频响曲线 ----

/// 计算一级滤波器的 RBJ 双二阶系数 `[b0, b1, b2, a0, a1, a2]`，公式与 equalizer-runtime.js 一致；
/// 只用于画曲线，不支持的类型返回 null。
List<double>? _coefficients(Map<String, dynamic> s, double fs) {
  final f = ((s['freq'] as num?)?.toDouble() ?? 1000).clamp(1.0, fs * 0.49);
  final q = (s['q'] as num?)?.toDouble() ?? 0.707;
  final gain = (s['gain'] as num?)?.toDouble() ?? 0;
  final w0 = 2 * math.pi * f / fs;
  final cos = math.cos(w0);
  final alpha = math.sin(w0) / (2 * q);
  final a = math.pow(10, gain / 40).toDouble();
  switch (s['type']) {
    case 'peaking':
      return [1 + alpha * a, -2 * cos, 1 - alpha * a, 1 + alpha / a, -2 * cos, 1 - alpha / a];
    case 'lowshelf':
      final k = 2 * math.sqrt(a) * alpha;
      return [
        a * (a + 1 - (a - 1) * cos + k), 2 * a * (a - 1 - (a + 1) * cos), a * (a + 1 - (a - 1) * cos - k),
        a + 1 + (a - 1) * cos + k, -2 * (a - 1 + (a + 1) * cos), a + 1 + (a - 1) * cos - k,
      ];
    case 'highshelf':
      final k = 2 * math.sqrt(a) * alpha;
      return [
        a * (a + 1 + (a - 1) * cos + k), -2 * a * (a - 1 + (a + 1) * cos), a * (a + 1 + (a - 1) * cos - k),
        a + 1 - (a - 1) * cos + k, 2 * (a - 1 - (a + 1) * cos), a + 1 - (a - 1) * cos - k,
      ];
    case 'lowpass':
      return [(1 - cos) / 2, 1 - cos, (1 - cos) / 2, 1 + alpha, -2 * cos, 1 - alpha];
    case 'highpass':
      return [(1 + cos) / 2, -(1 + cos), (1 + cos) / 2, 1 + alpha, -2 * cos, 1 - alpha];
  }
  return null;
}

/// 双二阶滤波器在 [freq] 处的幅度响应（dB）。
double _magnitudeDb(List<double> c, double freq, double fs) {
  final w = 2 * math.pi * freq / fs;
  final c1 = math.cos(w), s1 = math.sin(w), c2 = math.cos(2 * w), s2 = math.sin(2 * w);
  final nr = c[0] + c[1] * c1 + c[2] * c2, ni = -(c[1] * s1 + c[2] * s2);
  final dr = c[3] + c[4] * c1 + c[5] * c2, di = -(c[4] * s1 + c[5] * s2);
  return 10 * math.log((nr * nr + ni * ni) / (dr * dr + di * di)) / math.ln10;
}

/// 滤波器链在各频率 [freqs] 上的总增益（dB）；[withPreamp] 为 true 时计入前级增益。
List<double> equalizerResponse(EqualizerChain chain, List<double> freqs, {bool withPreamp = false, double sampleRate = 48000}) {
  final cs = [for (final s in chain.stages) ?_coefficients(s, sampleRate)];
  return [
    for (final f in freqs) cs.fold<double>(withPreamp ? chain.preamp : 0, (sum, c) => sum + _magnitudeDb(c, f, sampleRate)),
  ];
}

// ---- 应用到播放器 ----

/// 渲染代数，用于丢弃乱序完成的旧渲染结果。
int _generation = 0;

/// 按当前设置重新渲染并交给播放器。给出 [previewOptions] 时按这组选项试听，不保存。
///
/// 关闭均衡器或渲染失败时清空音效；失败原因写入 [equalizerError]。
Future<void> applyEqualizer({Map<String, dynamic>? previewOptions}) async {
  final generation = ++_generation;
  await initEqualizerRegistry();
  final script = selectedEqualizerScript;
  if (!equalizerEnabled || script == null) {
    currentEqualizerChain.value = EqualizerChain.flat;
    equalizerError.value = null;
    await trackPlayer.setAudioEffects(const []);
    return;
  }
  EqualizerChain chain;
  try {
    chain = await renderEqualizer(script, options: previewOptions, persist: previewOptions == null);
  } catch (e) {
    if (generation != _generation) return;
    logger.log.warn('equalizer render failed: ${script.id}: $e');
    equalizerError.value = e.toString();
    currentEqualizerChain.value = EqualizerChain.flat;
    await trackPlayer.setAudioEffects(const []);
    return;
  }
  // 拖动推子时多次渲染可能乱序完成，只采用最新一次
  if (generation != _generation) return;
  equalizerError.value = null;
  currentEqualizerChain.value = chain;
  await trackPlayer.setAudioEffects(equalizerEffects(chain));
}

Timer? _previewTimer;
Map<String, dynamic>? _pendingPreview;
bool _previewRunning = false;

/// 拖动推子时试听。同一时间最多一个渲染在跑，跑完再取最新的值，避免请求堆积。
void previewEqualizerOptions(Map<String, dynamic> values) {
  _pendingPreview = values;
  if (_previewRunning) return;
  _previewTimer?.cancel();
  _previewTimer = Timer(const Duration(milliseconds: 30), _runPreview);
}

Future<void> _runPreview() async {
  final values = _pendingPreview;
  if (values == null) return;
  _pendingPreview = null;
  _previewRunning = true;
  try {
    await applyEqualizer(previewOptions: values);
  } finally {
    _previewRunning = false;
  }
  if (_pendingPreview != null) unawaited(_runPreview());
}

/// 保存脚本 [scriptId] 的选项；若它正是当前所选脚本则立即生效。
Future<void> commitEqualizerOptions(String scriptId, Map<String, dynamic> values) async {
  _pendingPreview = null;
  await setEqualizerOptionValues(scriptId, values);
  if (selectedEqualizerScript?.id == scriptId) await applyEqualizer();
}

/// 开关均衡器；实际生效由设置变更监听触发。
void setEqualizerEnabled(bool enable) => updateSetting({enableSettingKey: enable});

/// 选用均衡器 [id] 并同时打开均衡器。
void selectEqualizer(String id) => updateSetting({idSettingKey: id, enableSettingKey: true});

void _onConfigUpdated(List<String> keys, Map<String, dynamic> _) {
  if (keys.contains(enableSettingKey) || keys.contains(idSettingKey)) unawaited(applyEqualizer());
}

bool _inited = false;

/// 启动时调用一次：监听设置变化，加载注册表并套用上次的均衡器。仓库里的均衡器随源仓库同步更新。
Future<void> initEqualizer() async {
  if (_inited) return;
  _inited = true;
  stateEvent.on('configUpdated', _onConfigUpdated);
  try {
    await applyEqualizer();
  } catch (e) {
    logger.log.warn('equalizer init failed: $e');
  }
}

// ---- 源仓库同步 ----

/// 处理源仓库同步中的 `equalizer/` 部分；当前所选脚本被更新或删除时重新生效。
Future<EqualizerRepoSyncResult> syncRepoEqualizers(String repoId, Map<String, String> sources, Set<String> excluded) async {
  final before = selectedEqualizerScript?.id;
  final result = await syncEqualizerRepoScripts(repoId, sources, excluded);
  if (before != null && (result.updated.contains(before) || result.removed.contains(before))) await applyEqualizer();
  return result;
}

/// 删除源仓库时一并删除其均衡器脚本；所选脚本被删时回退到内置均衡器并重新生效。
Future<void> removeRepoEqualizers(String repoId) async {
  final before = selectedEqualizerScript?.id;
  final ids = await removeRepoEqualizerScripts(repoId);
  if (ids.contains(before)) await applyEqualizer();
}

/// 源仓库 [repoId] 提供的均衡器数量。
int repoEqualizerCount(String repoId) => equalizerRepoScriptCount(repoId);
