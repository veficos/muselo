import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/config/constant.dart';
import 'package:muselo/core/player/shuffle_rounds.dart';

List<Map<String, dynamic>> songs(int n) => [for (var i = 0; i < n; i++) {'id': 's$i', 'name': 'Song $i'}];

void main() {
  test('every song plays once before any repeats', () async {
    final rounds = ShuffleRounds.memory();
    final list = songs(20);
    final rnd = math.Random(7);
    String? current;
    for (var round = 0; round < 3; round++) {
      final seen = <String>{};
      for (var i = 0; i < list.length; i++) {
        final idx = await rounds.pick('L1', list, currentId: current, random: rnd);
        final id = list[idx]['id'] as String;
        expect(seen.add(id), isTrue, reason: 'round $round repeated $id');
        await rounds.markPlayed('L1', id);
        current = id;
      }
      expect(seen.length, list.length);
    }
  });

  test('a new round never starts with the song that just played', () async {
    final list = songs(2);
    for (var seed = 0; seed < 20; seed++) {
      final r = ShuffleRounds.memory();
      await r.markPlayed('L', 's0');
      await r.markPlayed('L', 's1');
      expect(list[await r.pick('L', list, currentId: 's1', random: math.Random(seed))]['id'], 's0');
      expect(r.playedOf('L'), isEmpty);
    }
  });

  test('rounds are kept per list and new songs join the current round', () async {
    final rounds = ShuffleRounds.memory();
    await rounds.markPlayed('A', 's0');
    await rounds.markPlayed('A', 's1');
    expect(rounds.playedOf('B'), isEmpty);
    final list = songs(3);
    expect(list[await rounds.pick('A', list)]['id'], 's2');
    // 新加入列表的歌本轮还没播过，应当可以被选中。
    final grown = [...list, {'id': 's9'}];
    await rounds.markPlayed('A', 's2');
    expect(grown[await rounds.pick('A', grown)]['id'], 's9');
  });

  test('random modes', () {
    expect(isRandomToggleMode(MusicToggleMode.random), isTrue);
    expect(isRandomToggleMode(MusicToggleMode.shuffle), isTrue);
    expect(isRandomToggleMode(MusicToggleMode.listLoop), isFalse);
    expect(musicToggleModeList.indexOf(MusicToggleMode.shuffle), musicToggleModeList.indexOf(MusicToggleMode.random) + 1);
  });
}
