import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:muselo/core/equalizer/index.dart';
import 'package:muselo/core/theme_engine/engine.dart';
import 'package:muselo/utils/plugin_folders.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit, databaseFactoryFfi;

// 均衡器测试：内置脚本清单、QuickJS 沙箱里的 describe/render、频响计算与脚本注册表。
// 需要 QuickJS 原生库的用例在找不到库时跳过。

Future<ThemeJobResult> _job(ThemeJob job) async => (await runHostedScriptJobs(equalizerRuntimeAsset, equalizerHost, [job])).single;

bool _quickJsAvailable() {
  try {
    DynamicLibrary.open(Platform.isLinux ? 'libquickjs_c_bridge_plugin.so' : 'quickjs_c_bridge_plugin.dll');
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skipJs = _quickJsAvailable() ? false : 'QuickJS native library not found (set LD_LIBRARY_PATH to the Linux bundle lib dir)';

  test('every built-in equalizer declares an id matching its file and all three names', () {
    final ids = (jsonDecode(File('assets/equalizers/index.json').readAsStringSync()) as List).cast<String>();
    expect(ids, contains(defaultEqualizerId));
    for (final id in ids) {
      final s = EqualizerScript(id: id, builtin: true, script: File('assets/equalizers/$id.js').readAsStringSync());
      expect(s.meta.id, id, reason: id);
      expect(s.meta.names.keys, containsAll(['', 'zh-tw', 'en-us']), reason: id);
    }
  });

  group('runtime', () {
    final graphic = File('assets/equalizers/graphic10.js').readAsStringSync();

    test('describe lists ten band sliders and the presets', () async {
      final r = await _job(ThemeJob.describe(graphic));
      expect(r.error, isNull);
      final d = EqualizerDescriptor.fromJson(r.data!);
      expect(d.options.where((o) => o['band'] == true), hasLength(10));
      expect(d.presets, hasLength(7));
      expect(d.presetNameOf(d.defaults), isNotNull);
    }, skip: skipJs);

    test('render turns band gains into peaking filters with an automatic preamp', () async {
      final r = await _job(ThemeJob.render(graphic, {
        'options': {'band0': 6, 'band5': -3, 'band9': 99},
        'platform': 'linux',
        'locale': 'zh-cn',
      }));
      expect(r.error, isNull);
      final chain = EqualizerChain.fromJson(r.data!);
      expect(chain.stages.map((s) => s['freq']), [32, 1000, 16000]);
      // 超出滑杆范围的增益被钳制到 +12 dB。
      expect(chain.stages.last['gain'], 12);
      // 自动前级增益只抵消最大提升（约 +12 dB）的一半，剩余余量交给末端限幅器处理。
      expect(chain.preamp, lessThan(-5.5));
      expect(chain.preamp, greaterThan(-7));
    }, skip: skipJs);

    test('scripts are sandboxed and validated', () async {
      const header = '/**\n * @name t\n */\n';
      final noDefine = await _job(const ThemeJob.describe('${header}1'));
      expect(noDefine.error, contains('defineEqualizer'));
      final badStage = await _job(ThemeJob.render(
        "${header}muselo.defineEqualizer({ render: () => ({ stages: [{ type: 'amovie', freq: 1 }] }) })",
        {'options': {}},
      ));
      expect(badStage.error, contains('type must be one of'));
      final tooMany = await _job(ThemeJob.render(
        "${header}muselo.defineEqualizer({ render: () => ({ stages: Array.from({ length: 40 }, () => muselo.eq.peaking(1000, 1)) }) })",
        {'options': {}},
      ));
      expect(tooMany.error, contains('more than 32'));
      final clamped = await _job(ThemeJob.render(
        "${header}muselo.defineEqualizer({ render: () => ({ preamp: -99, stages: [muselo.eq.highpass(1), muselo.eq.stereo(9)] }) })",
        {'options': {}},
      ));
      expect(clamped.data!['preamp'], -30);
      expect(clamped.data!['stages'], [
        {'type': 'highpass', 'freq': 10, 'q': 0.707},
        {'type': 'stereo', 'width': 3},
      ]);
    }, skip: skipJs);
  });

  test('chains map to mpv filters ending with the limiter that carries the preamp', () {
    final effects = equalizerEffects(const EqualizerChain(-6, [
      {'type': 'peaking', 'freq': 1000, 'gain': 3, 'q': 1.4},
      {'type': 'lowshelf', 'freq': 100, 'gain': 4, 'q': 0.7},
      {'type': 'highshelf', 'freq': 8000, 'gain': -2, 'q': 0.7},
      {'type': 'highpass', 'freq': 30, 'q': 0.707},
      {'type': 'lowpass', 'freq': 18000, 'q': 0.707},
      {'type': 'crossfeed', 'strength': 0.4, 'range': 0.5},
      {'type': 'stereo', 'width': 1.5},
      {'type': 'exciter', 'amount': 2},
      {'type': 'unknown'},
    ]));
    expect(effects.map((e) => e.filterName), [
      'equalizer', 'lowshelf', 'highshelf', 'highpass', 'lowpass', 'crossfeed', 'extrastereo', 'crystalizer', 'alimiter',
    ]);
    final eq = effects.first as EqualizerEffect;
    expect(eq.frequency, 1000);
    expect(eq.gain, 3);
    expect(eq.width, 1.4);
    expect(eq.widthType, EqualizerWidthType.q);
    final limiter = effects.last as AlimiterEffect;
    expect(limiter.levelIn, closeTo(0.501, 0.001));
    expect(limiter.level, isFalse);
    expect(effects.first.toFilterString(), contains('equalizer'));
  });

  registryMain(skipJs);

  test('response math matches the filter definitions', () {
    final r = equalizerResponse(const EqualizerChain(-3, [
      {'type': 'peaking', 'freq': 1000, 'gain': 6, 'q': 1.4},
    ]), [1000, 20, 20000]);
    expect(r[0], closeTo(6, 0.01));
    expect(r[1].abs(), lessThan(0.05));
    expect(r[2].abs(), lessThan(0.2));
    final shelf = equalizerResponse(const EqualizerChain(0, [
      {'type': 'lowshelf', 'freq': 200, 'gain': -6, 'q': 0.707},
    ]), [20, 10000]);
    expect(shelf[0], closeTo(-6, 0.1));
    expect(shelf[1].abs(), lessThan(0.05));
    final withPreamp = equalizerResponse(const EqualizerChain(-3, []), [1000], withPreamp: true);
    expect(withPreamp.single, -3);
  });
}

String _script(String name, {String gain = '3', String extra = ''}) => '''/**
 * @name $name
 * @version 1.0.0
 */
$extra
muselo.defineEqualizer({ options: [{ type: 'switch', key: 'on', default: true }], render: (ctx) => ({ stages: ctx.options.on ? [muselo.eq.peaking(1000, $gain)] : [] }) })
''';

void registryMain(Object skipJs) {
  group('registry', () {
    // 注册表的存储改用 sqflite 的 FFI 实现。
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      // FFI 的数据库放在 .dart_tool 下且跨运行保留，必须先删掉上次留下的数据。
      await databaseFactoryFfi.deleteDatabase('${await databaseFactoryFfi.getDatabasesPath()}/AsyncStorage');
    });
    setUp(resetEqualizerRegistryForTest);

    test('repo sync adds, updates, keeps the old version when an update breaks, and removes', () async {
      await initEqualizerRegistry();
      var r = await syncEqualizerRepoForTest('eqrepo_1', {'a': _script('A'), 'b': '/** no header */ 1', 'c': _script('C')});
      expect(r.added, ['eqrepo_1.a', 'eqrepo_1.c']);
      expect(r.failed, ['b']);
      expect(findEqualizerScript('eqrepo_1.a')!.name, 'A');
      expect(equalizerRepoScriptCount('eqrepo_1'), 2);
      await setEqualizerOptionValues('eqrepo_1.c', {'on': false});

      r = await syncEqualizerRepoForTest('eqrepo_1', {'a': _script('A', gain: '5'), 'c': _script('C', extra: 'throw new Error("broken")'), 'd': _script('D')});
      expect(r.updated, ['eqrepo_1.a']);
      expect(r.added, ['eqrepo_1.d']);
      expect(r.failed, ['c']);
      // c 的新版本校验失败，应保留旧版本及其选项值。
      expect(findEqualizerScript('eqrepo_1.c'), isNotNull);
      expect(equalizerOptionValues('eqrepo_1.c'), {'on': false});
      final chain = await renderEqualizer(findEqualizerScript('eqrepo_1.a')!);
      expect(chain.stages.single['gain'], 5);

      r = await syncEqualizerRepoForTest('eqrepo_1', {'a': _script('A', gain: '5')});
      expect(r.removed, unorderedEquals(['eqrepo_1.c', 'eqrepo_1.d']));
      expect(equalizerOptionValues('eqrepo_1.c'), isEmpty);
      expect(importedEqualizerScripts.map((s) => s.id), ['eqrepo_1.a']);
      // 内置均衡器总是排在列表最前。
      expect(allEqualizerScripts.first.id, defaultEqualizerId);
    }, skip: skipJs);

    test('single script import derives a stable id and validates', () async {
      final s = await importEqualizerScript(_script('Mine', extra: '// @id is not in the header').replaceFirst(' * @version', ' * @id my eq!\n * @version'));
      expect(s.id, 'ext_my_eq_');
      final again = await importEqualizerScript(_script('Mine 2').replaceFirst(' * @version', ' * @id my eq!\n * @version'));
      expect(again.id, s.id);
      expect(importedEqualizerScripts.where((x) => x.id.startsWith('ext_')), hasLength(1));
      await expectLater(importEqualizerScript('/**\n * @name X\n */\nmuselo.defineEqualizer({})'), throwsA(isA<EqualizerException>()));
      await expectLater(importEqualizerScript('muselo.defineEqualizer({ render: () => ({}) })'), throwsA(isA<EqualizerException>()));
      await removeEqualizerScripts([s.id]);
      expect(importedEqualizerScripts.where((x) => x.id.startsWith('ext_')), isEmpty);
    }, skip: skipJs);

    test('scripts live in plugins/equalizer-source: imports write files, drop-ins load, deletes remove', () async {
      final tmp = await Directory.systemTemp.createTemp('muselo_eq_plugins_');
      addTearDown(() async {
        resetPluginFoldersForTest();
        await tmp.delete(recursive: true);
      });
      await initPluginFolders(root: tmp.path);
      final folder = pluginFolderPath(PluginKind.equalizer);

      final s = await importEqualizerScript(_script('Imported').replaceFirst(' * @version', ' * @id imp\n * @version'));
      final rel = findEqualizerScript(s.id)!.file;
      expect(rel, startsWith('equalizer-source/'));
      expect(pluginFileOf(rel!).readAsStringSync(), contains('Imported'));
      expect((await syncEqualizerFiles()).isEmpty, isTrue);

      final drop = File('$folder/drop.js')..writeAsStringSync(_script('Dropped').replaceFirst(' * @version', ' * @id dropped\n * @version'));
      File('$folder/broken.js').writeAsStringSync('/**\n * @name X\n */\nmuselo.defineEqualizer({})');
      var r = await syncEqualizerFiles();
      expect(r.added, ['ext_dropped']);
      expect(findEqualizerScript('ext_dropped')!.name, 'Dropped');

      drop.writeAsStringSync(_script('Dropped 2', gain: '7').replaceFirst(' * @version', ' * @id dropped\n * @version'));
      r = await syncEqualizerFiles();
      expect(r.changed, ['ext_dropped']);
      expect((await renderEqualizer(findEqualizerScript('ext_dropped')!)).stages.single['gain'], 7);

      drop.deleteSync();
      r = await syncEqualizerFiles();
      expect(r.removed, ['ext_dropped']);
      expect(findEqualizerScript('ext_dropped'), isNull);

      await removeEqualizerScripts([s.id]);
      expect(pluginFileOf(rel).existsSync(), isFalse);
    }, skip: skipJs);
  });
}
