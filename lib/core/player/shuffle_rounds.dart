import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../config/constant.dart' show MusicToggleMode;
import '../../plugins/storage.dart';
import '../../utils/log.dart';

// 假随机（洗牌）播放：按列表记录「本轮」已播放过的歌曲，随机挑下一首时只从本轮还没播过的歌曲里选，
// 列表里的歌都播过一次后才开始新一轮。
//
// 与「随机播放」的区别：随机播放只靠内存中的已播放列表避免重复，重启应用、切换列表或播放模式后就清空；
// 这里的记录按列表持久化到本地，不受上述操作影响，直到整轮播完。

const _storageKey = '@shuffle_rounds';

/// 最多保留记录的列表数（按最近使用淘汰），避免记录无限增长。
const _maxLists = 50;

/// 是否为随机类播放模式（随机、假随机）。这类模式都会把播放过的歌曲记入已播放列表（用于上一首/下一首回溯），
/// 并预先确定下一首。
bool isRandomToggleMode(dynamic mode) => mode == MusicToggleMode.random || mode == MusicToggleMode.shuffle;

/// 假随机的「本轮已播放」记录（单例）。写入在 2 秒后合并保存。
class ShuffleRounds {
  ShuffleRounds._() : _persist = true;
  static final instance = ShuffleRounds._();

  /// 只在内存中记录、不读写本地存储的实例，供单元测试使用。
  @visibleForTesting
  ShuffleRounds.memory() : _persist = false, _loading = Future.value();

  final bool _persist;

  /// 列表 id → 本轮已播放的歌曲 id；Map 的插入顺序即最近使用顺序。
  final Map<String, Set<String>> _rounds = {};
  Future<void>? _loading;
  Timer? _saveTimer;

  /// 从本地存储加载记录，只执行一次。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final data = await getData<Map<String, dynamic>>(_storageKey);
      data?.forEach((listId, ids) {
        if (ids is List) _rounds[listId] = {for (final id in ids) '$id'};
      });
    } catch (error) {
      log.warn('[假随机] 读取播放记录失败：$error');
    }
  }

  /// [listId] 本轮已播放的歌曲 id（副本），供测试与调试使用。
  Set<String> playedOf(dynamic listId) => {...?_rounds['$listId']};

  /// 记录一首歌在 [listId] 本轮已播放，并把该列表移到最近使用的位置。
  Future<void> markPlayed(dynamic listId, dynamic songId) async {
    if (listId == null || songId == null) return;
    await ensureLoaded();
    final key = '$listId';
    final played = _rounds.remove(key) ?? <String>{};
    played.add('$songId');
    _rounds[key] = played;
    while (_rounds.length > _maxLists) {
      _rounds.remove(_rounds.keys.first);
    }
    _scheduleSave();
  }

  /// 从 [candidates]（已去掉不喜欢、不可播放的歌曲）中随机挑下一首的下标，只选本轮没播过的。
  ///
  /// 全部播过时开始新一轮：清空记录（列表里已删除的歌曲也随之清掉）。新一轮的第一首不选 [currentId]，
  /// 当前歌曲也不算作新一轮已播放，它会在新一轮稍后再播一次。[candidates] 为空时返回 -1。
  /// [random] 仅供测试注入。
  Future<int> pick(dynamic listId, List<Map<String, dynamic>> candidates, {dynamic currentId, math.Random? random}) async {
    if (candidates.isEmpty) return -1;
    await ensureLoaded();
    final rnd = random ?? math.Random();
    final key = '$listId';
    final played = _rounds[key] ?? const <String>{};
    final fresh = <int>[
      for (var i = 0; i < candidates.length; i++)
        if (!played.contains('${candidates[i]['id']}')) i,
    ];
    if (fresh.isNotEmpty) return fresh[rnd.nextInt(fresh.length)];

    // 一轮结束：重新开始，只是不要紧接着重复当前歌曲
    final current = currentId == null ? null : '$currentId';
    _rounds[key] = {};
    _scheduleSave();
    final pool = <int>[
      for (var i = 0; i < candidates.length; i++)
        if ('${candidates[i]['id']}' != current) i,
    ];
    if (pool.isEmpty) return 0;
    return pool[rnd.nextInt(pool.length)];
  }

  void _scheduleSave() {
    if (!_persist) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      saveData(_storageKey, {for (final e in _rounds.entries) e.key: e.value.toList()}).catchError((Object error) {
        log.warn('[假随机] 保存播放记录失败：$error');
      });
    });
  }
}
