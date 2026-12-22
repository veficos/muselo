import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../store/setting/state.dart';
import '../theme/themes/index.dart' show isEffectiveDark, slotThemeId;
import '../utils/data.dart' as data;
import '../utils/log.dart' as logger;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../utils/platform_features.dart' show isDesktopPlatform;
import '../utils/plugin_folders.dart';
import 'api_source.dart';
import 'equalizer/index.dart' show applyEqualizer;
import 'equalizer/registry.dart' show syncEqualizerFiles;
import 'music_repo.dart' show excludeRepoSource;
import 'theme.dart' as core_theme;
import 'theme_engine/registry.dart' show defaultDarkThemeId, defaultLightThemeId, syncThemeFiles;
import 'user_api.dart' show setUserApiList, syncScriptSources;

/// 插件脚本文件夹（`Plugins/<种类>-source`）与已载入脚本的同步：
/// PC 上监视文件夹变化，手机回到前台时检查，设置页也可以手动「重新载入脚本」。
/// 用户放进去的 .js 会被载入，删除文件即移除，改过的文件重新加载。

Future<void>? _running;
var _again = false;

/// 扫描全部插件文件夹并让音乐源、音频源、平台源、主题与均衡器跟上；同一时间只跑一次，期间的请求合并为再跑一次。
Future<void> rescanPluginScripts() {
  if (_running != null) {
    _again = true;
    return _running!;
  }
  final done = Completer<void>();
  _running = done.future;
  () async {
    try {
      do {
        _again = false;
        await _scan();
      } while (_again);
    } finally {
      _running = null;
      done.complete();
    }
  }();
  return done.future;
}

Future<void> _scan() async {
  if (!pluginFoldersReady) return;
  try {
    await _scanUserApis();
  } catch (e) {
    logger.log.warn('plugin scan (sources) failed: $e');
  }
  try {
    await _scanThemes();
  } catch (e) {
    logger.log.warn('plugin scan (themes) failed: $e');
  }
  try {
    await _scanEqualizers();
  } catch (e) {
    logger.log.warn('plugin scan (equalizers) failed: $e');
  }
}

Future<void> _scanUserApis() async {
  final r = await data.syncUserApiFiles();
  if (r.isEmpty) return;
  setUserApiList(data.currentUserApiList());
  // 用户删掉了仓库里某个源的文件：之后仓库更新时不再导入它。
  for (final info in r.removed) {
    if (info['repo'] != null) await excludeRepoSource(info);
  }
  // 还没有可用的音乐源时，启用新放入的第一个音乐源脚本。
  final current = settingState.setting['common.apiSource']?.toString() ?? '';
  final list = data.currentUserApiList();
  if (current.isEmpty || !list.any((a) => a['id'] == current)) {
    final added = list.where((a) => r.added.contains(a['id']) && userApiKindOf(a) == 'music').firstOrNull;
    if (added != null) {
      setApiSource(added['id']);
      syncScriptSources(reload: r.changed);
      return;
    }
  }
  reconcileApiSources(reload: r.changed);
}

Future<void> _scanThemes() async {
  final r = await syncThemeFiles();
  if (r.isEmpty) return;
  final light = slotThemeId(false);
  final dark = slotThemeId(true);
  if (r.removed.contains(light)) await core_theme.selectTheme(defaultLightThemeId, dark: false);
  if (r.removed.contains(dark)) await core_theme.selectTheme(defaultDarkThemeId, dark: true);
  final active = slotThemeId(isEffectiveDark());
  if (r.removed.contains(light) || r.removed.contains(dark) || r.changed.contains(active)) {
    await core_theme.refreshTheme();
  }
}

Future<void> _scanEqualizers() async {
  final r = await syncEqualizerFiles();
  if (r.isEmpty) return;
  final selected = settingState.setting['player.equalizer.id']?.toString();
  if (r.changed.contains(selected) || r.removed.contains(selected)) await applyEqualizer();
}

// ------------------------------------------------------------------ triggers

final _watchers = <StreamSubscription<FileSystemEvent>>[];
Timer? _debounce;
AppLifecycleListener? _lifecycle;
DateTime _lastResumeScan = DateTime.fromMillisecondsSinceEpoch(0);

void _schedule() {
  _debounce?.cancel();
  _debounce = Timer(const Duration(seconds: 1), () => unawaited(rescanPluginScripts()));
}

/// 启动完成后调用：先扫描一次（主题、均衡器的新文件要跑脚本校验，放在启动之后），
/// 然后 PC 上监视文件夹，手机上回到前台时重新检查。
void startPluginScriptWatch() {
  if (!pluginFoldersReady) return;
  unawaited(rescanPluginScripts());
  if (isDesktopPlatform) {
    _watch();
  } else {
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        final now = DateTime.now();
        if (now.difference(_lastResumeScan) < const Duration(seconds: 3)) return;
        _lastResumeScan = now;
        unawaited(rescanPluginScripts());
      },
    );
  }
}

void _watch() {
  if (_watchers.isNotEmpty) return;
  bool relevant(FileSystemEvent e) {
    final name = e.path.split(RegExp(r'[\\/]')).last.toLowerCase();
    return name.endsWith('.js') || e.isDirectory;
  }

  void listen(Directory dir, {bool recursive = false}) {
    try {
      _watchers.add(
        dir.watch(recursive: recursive).listen(
          (e) {
            if (relevant(e)) _schedule();
          },
          onError: (Object e) => logger.log.warn('plugin watch ${dir.path}: $e'),
        ),
      );
    } catch (e) {
      logger.log.warn('plugin watch ${dir.path}: $e');
    }
  }

  // Linux 的 inotify 不支持递归监视：逐个监视各类文件夹。
  if (Platform.isLinux) {
    for (final kind in PluginKind.values) {
      listen(Directory(pluginFolderPath(kind)));
    }
  } else {
    listen(pluginsRoot, recursive: true);
  }
}

/// 退出前取消监视。
void stopPluginScriptWatch() {
  _debounce?.cancel();
  for (final w in _watchers) {
    unawaited(w.cancel());
  }
  _watchers.clear();
  _lifecycle?.dispose();
  _lifecycle = null;
}
