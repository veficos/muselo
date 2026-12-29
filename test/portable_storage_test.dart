import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:muselo/utils/portable_storage.dart';

// 绿色版（便携）存储测试：把应用目录重定向到程序所在文件夹，并一次性迁移旧数据。

/// 模拟非便携模式下的系统目录（Windows 上即 %APPDATA%\com.muselo\Muselo 与「文档」）。
class _SystemPaths extends PathProviderPlatform {
  final String support;
  final String documents;
  _SystemPaths(this.support, this.documents);
  @override
  Future<String?> getApplicationSupportPath() async => support;
  @override
  Future<String?> getApplicationDocumentsPath() async => documents;
  @override
  Future<String?> getTemporaryPath() async => '$support/tmp';
  @override
  Future<String?> getDownloadsPath() async => '$documents/Downloads';
}

void main() {
  late Directory tmp;
  late PathProviderPlatform original;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('portable_');
    original = PathProviderPlatform.instance;
    portableLayout = null;
  });
  tearDown(() {
    PathProviderPlatform.instance = original;
    portableLayout = null;
    tmp.deleteSync(recursive: true);
  });

  test('redirects every app directory into the program folder and copies old data once', () async {
    final support = Directory('${tmp.path}/appdata')..createSync();
    final documents = Directory('${tmp.path}/docs')..createSync();
    File('${support.path}/AsyncStorage').writeAsStringSync('db');
    File('${support.path}/window_state.json').writeAsStringSync('{}');
    Directory('${support.path}/list_covers').createSync();
    File('${support.path}/list_covers/a.jpg').writeAsStringSync('img');
    Directory('${support.path}/cloud_downloads').createSync();
    File('${support.path}/cloud_downloads/song.mp3').writeAsStringSync('mp3');
    File('${support.path}/libCachedImageData.json').writeAsStringSync('{}');
    Directory('${documents.path}/theme_images').createSync();
    File('${documents.path}/theme_images/bg.png').writeAsStringSync('png');
    PathProviderPlatform.instance = _SystemPaths(support.path, documents.path);

    final program = Directory('${tmp.path}/Muselo')..createSync();
    await initPortableStorage(force: true, programDir: program.path);

    final sep = Platform.pathSeparator;
    final p = PathProviderPlatform.instance;
    expect(await p.getApplicationSupportPath(), '${program.path}${sep}UserData');
    expect(await p.getApplicationDocumentsPath(), '${program.path}${sep}UserData');
    expect(await p.getTemporaryPath(), '${program.path}${sep}Cache${sep}Temp');
    expect(await p.getApplicationCachePath(), '${program.path}${sep}Cache');
    expect(await p.getDownloadsPath(), '${documents.path}/Downloads');
    expect(portableLayout!.downloads, '${program.path}${sep}Downloads');
    expect(portableLayout!.songCache, '${program.path}${sep}Cache${sep}Songs');

    final data = '${program.path}${sep}UserData';
    expect(File('$data${sep}AsyncStorage').readAsStringSync(), 'db');
    expect(File('$data${sep}window_state.json').existsSync(), isTrue);
    expect(File('$data${sep}list_covers${sep}a.jpg').existsSync(), isTrue);
    expect(File('$data${sep}theme_images${sep}bg.png').existsSync(), isTrue);
    // 网盘下载和图片缓存索引不迁移；原位置的数据保持不动。
    expect(Directory('$data${sep}cloud_downloads').existsSync(), isFalse);
    expect(File('$data${sep}libCachedImageData.json').existsSync(), isFalse);
    expect(File('${support.path}/AsyncStorage').existsSync(), isTrue);

    // 程序目录里已有绿色版数据时，不再用旧数据覆盖。
    File('$data${sep}AsyncStorage').writeAsStringSync('new');
    PathProviderPlatform.instance = _SystemPaths(support.path, documents.path);
    await initPortableStorage(force: true, programDir: program.path);
    expect(File('$data${sep}AsyncStorage').readAsStringSync(), 'new');
  });

  test('stays on system folders when the program folder is not writable', () async {
    final system = _SystemPaths('${tmp.path}/appdata', '${tmp.path}/docs');
    PathProviderPlatform.instance = system;
    final program = Directory('${tmp.path}/ro')..createSync();
    await Process.run('chmod', ['555', program.path]);
    if (Platform.environment['USER'] == 'root') {
      // root 不受权限位限制，无法模拟只读目录。
      markTestSkipped('running as root');
      return;
    }
    await initPortableStorage(force: true, programDir: program.path);
    expect(PathProviderPlatform.instance, same(system));
    expect(portableLayout, isNull);
  });
}
