import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/data.dart' as data;
import 'package:muselo/utils/plugin_folders.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit, databaseFactoryFfi;

// 插件文件夹测试：目录布局与显示路径、旧目录改名，以及脚本文件与源列表之间的双向同步。
// 数据库和插件根目录都放在临时目录里，与其他测试隔离。

const _music = '/**\n * @name Drop In\n * @version 1.0.0\n */\nconsole.log(1)\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tmp = await Directory.systemTemp.createTemp('muselo_plugins_');
    // 数据库也放进本测试的临时目录，避免与其他测试文件共用同一个库。
    await databaseFactoryFfi.setDatabasesPath('${tmp.path}/db');
    await initPluginFolders(root: '${tmp.path}/plugins');
  });

  tearDownAll(() async {
    resetPluginFoldersForTest();
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('plugin folder names and source-type mapping', () {
    expect(PluginKind.values.map((k) => k.folder), ['music-source', 'audio-source', 'platform-source', 'theme-source', 'equalizer-source']);
    expect(PluginKind.ofSourceType(''), PluginKind.music);
    expect(PluginKind.ofSourceType('audio'), PluginKind.audio);
    expect(PluginKind.ofSourceType('platform'), PluginKind.platform);
    for (final k in PluginKind.values) {
      expect(Directory(pluginFolderPath(k)).existsSync(), isTrue, reason: k.folder);
    }
  });

  test('folder location is shown as the levels a file manager shows', () {
    expect(
      pluginFolderDisplaySegments('/var/mobile/Containers/Data/Application/ABC/Documents/Plugins/music-source',
          ios: true, android: false, docsDir: '/var/mobile/Containers/Data/Application/ABC/Documents', deviceLabel: '我的 iPhone'),
      ['我的 iPhone', 'Muselo', 'Plugins', 'music-source'],
    );
    expect(
      pluginFolderDisplaySegments('/storage/emulated/0/Android/data/com.muselo.app/files/Plugins/theme-source',
          ios: false, android: true, storageLabel: '内部存储'),
      ['内部存储', 'Android', 'data', 'com.muselo.app', 'files', 'Plugins', 'theme-source'],
    );
    // 不在已知位置下的路径直接按分隔符逐级拆开。
    expect(pluginFolderDisplaySegments('/data/user/0/x/plugins/audio-source', ios: false, android: true), ['data', 'user', '0', 'x', 'plugins', 'audio-source']);
    expect(pluginFolderDisplaySegments(r'D:\Muselo\Plugins\music-source', ios: false, android: false), ['D:', 'Muselo', 'Plugins', 'music-source']);
  });

  test('the legacy lowercase plugins folder is renamed to Plugins, keeping its scripts', () async {
    final parent = await Directory.systemTemp.createTemp('muselo_rename_');
    addTearDown(() => parent.delete(recursive: true));
    File('${parent.path}/plugins/music-source/a.js')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    await renameLegacyPluginsFolder(parent.path);
    final names = parent.listSync().map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last).toList();
    expect(names, ['Plugins']);
    expect(File('${parent.path}/Plugins/music-source/a.js').readAsStringSync(), 'x');
    // 已经叫 Plugins 时什么也不做；父目录不存在也不报错。
    await renameLegacyPluginsFolder(parent.path);
    await renameLegacyPluginsFolder('${parent.path}/missing');
    expect(Directory('${parent.path}/Plugins').existsSync(), isTrue);
  });

  test('a dropped-in script becomes a source; edits reload it; deleting the file removes it', () async {
    expect(await data.getUserApiList(), isEmpty);

    // 往音乐源文件夹放入一个脚本。
    final file = File('${pluginFolderPath(PluginKind.music)}/drop.js')..writeAsStringSync(_music);
    var r = await data.syncUserApiFiles();
    expect(r.added, hasLength(1));
    final id = r.added.single;
    var info = data.currentUserApiList().single;
    expect(info['name'], 'Drop In');
    expect(info['type'], '');
    expect(info['file'], 'music-source/drop.js');
    expect(await data.getUserApiScript(id), _music);

    // 再扫描一次应没有任何变化。
    expect((await data.syncUserApiFiles()).isEmpty, isTrue);

    // 修改文件后名称随脚本头更新，id 保持不变。
    file.writeAsStringSync(_music.replaceFirst('Drop In', 'Renamed').replaceFirst('console.log(1)', 'console.log(22)'));
    r = await data.syncUserApiFiles();
    expect(r.changed, [id]);
    info = data.currentUserApiList().single;
    expect(info['name'], 'Renamed');
    expect(info['id'], id);

    // 没有 /* */ 头部的文件被忽略；音频源文件夹里的脚本默认归为音频源。
    File('${pluginFolderPath(PluginKind.music)}/bad.js').writeAsStringSync('console.log(1)');
    File('${pluginFolderPath(PluginKind.audio)}/a.js').writeAsStringSync(_music.replaceFirst('Drop In', 'Audio'));
    r = await data.syncUserApiFiles();
    expect(r.added, hasLength(1));
    expect(data.currentUserApiList().firstWhere((a) => a['name'] == 'Audio')['type'], 'audio');

    // 删除文件即从源列表移除。
    file.deleteSync();
    r = await data.syncUserApiFiles();
    expect(r.removed.map((a) => a['id']), [id]);
    expect(data.currentUserApiList().map((a) => a['name']), ['Audio']);
  });

  test('sources added in the app are written as files, and removing deletes the file', () async {
    final info = await data.addUserApi(_music.replaceFirst('Drop In', 'Imported'), null, 'platform');
    expect(info['type'], 'platform');
    final rel = info['file'] as String;
    expect(rel, startsWith('platform-source/'));
    expect(pluginFileOf(rel).readAsStringSync(), contains('Imported'));
    expect(info.containsKey('script'), isFalse);
    // 应用自己写入的文件不应被当成用户新放入的脚本。
    expect((await data.syncUserApiFiles()).isEmpty, isTrue);

    await data.removeUserApi([info['id'] as String]);
    expect(pluginFileOf(rel).existsSync(), isFalse);
    expect((await data.syncUserApiFiles()).isEmpty, isTrue);
  });
}
