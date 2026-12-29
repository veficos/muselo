import 'dart:async';
import 'dart:io' show FileSystemEntity;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../config/constant.dart' show ListIds;
import '../event/app_event.dart' show appEvent;
import '../core/common.dart' show setNavActiveId;
import '../core/list.dart' show createList;
import '../core/local_folder_lists.dart' show isLocalAudioFile, scanLocalFolders;
import '../core/player/player.dart' show playListById;
import '../lang/i18n.dart';
import '../navigation/navigation.dart' show popToHomeScreen;
import '../screens/home/views/mylist/index.dart' show requestOpenMyList;
import '../screens/home/views/mylist/my_list/list_action.dart' show handleImportLocalPaths;
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import '../utils/tools.dart' show toast, showFailureAlert;
import 'shell/controls.dart' show DesktopText;

/// 把拖入的路径分为文件夹、支持的歌曲文件和被跳过的文件数；[isDir] 便于测试时替换文件系统判断。
@visibleForTesting
({List<String> dirs, List<String> songs, int skipped}) classifyDroppedPaths(Iterable<String> paths, bool Function(String path) isDir) {
  final dirs = <String>[];
  final songs = <String>[];
  var skipped = 0;
  for (final path in paths) {
    if (isDir(path)) {
      dirs.add(path);
    } else if (isLocalAudioFile(p.basename(path))) {
      songs.add(path);
    } else {
      skipped++;
    }
  }
  return (dirs: dirs, songs: songs, skipped: skipped);
}

/// 拖入文件夹时新建的歌单名：取文件夹名；盘符根目录等取不到名字时用完整路径。
@visibleForTesting
String droppedFolderListName(String dir) {
  final name = p.basename(p.normalize(dir));
  return name.isEmpty || name == p.separator ? dir : name;
}

/// 同一毫秒内创建多个歌单时用来区分 id 的序号。
var _seq = 0;

/// 处理拖进窗口的文件：
/// - 文件夹：各新建一个同名歌单，后台导入其中（含子文件夹）的歌曲，并打开第一个新歌单；空文件夹弹失败提示；
/// - 歌曲文件：加入「播放列表」（默认列表），导入后播放第一首并在列表中定位到它。
/// 同时拖入两者时以歌曲的处理为准，不再打开新歌单。全部都不支持时 toast 提示。
Future<void> handleDesktopDrop(List<String> paths) async {
  final r = classifyDroppedPaths(paths, FileSystemEntity.isDirectorySync);
  if (r.dirs.isEmpty && r.songs.isEmpty) {
    toast(i18n.t('desktop_drop_unsupported'));
    return;
  }

  final created = <String>[];
  for (final dir in r.dirs) {
    final folders = await scanLocalFolders(dir, skipRootDirs: const {});
    final files = [for (final f in folders) ...f.files];
    if (files.isEmpty) {
      await showFailureAlert(i18n.t('list_select_local_file_empty_tip'), message: droppedFolderListName(dir));
      continue;
    }
    final id = 'userlist_${DateTime.now().millisecondsSinceEpoch}_${_seq++}';
    await createList(name: droppedFolderListName(dir), id: id);
    created.add(id);
    unawaited(handleImportLocalPaths({'id': id}, files));
  }

  if (r.songs.isNotEmpty) {
    final first = r.songs.first;
    unawaited(handleImportLocalPaths({'id': ListIds.defaultList}, r.songs, onAdded: () async {
      await popToHomeScreen();
      await playListById(ListIds.defaultList, first);
      appEvent.jumpListPosition();
    }));
  } else if (created.isNotEmpty) {
    await popToHomeScreen();
    setNavActiveId('nav_love');
    requestOpenMyList(created.first);
  }
}

/// PC 窗口的拖放区：拖着文件经过时盖一层提示，松手后交给 [handleDesktopDrop] 导入。
class DesktopDropTarget extends StatefulWidget {
  final Widget child;
  const DesktopDropTarget({super.key, required this.child});

  @override
  State<DesktopDropTarget> createState() => _DesktopDropTargetState();
}

class _DesktopDropTargetState extends State<DesktopDropTarget> {
  bool _dragging = false;

  void _setDragging(bool v) {
    if (v != _dragging && mounted) setState(() => _dragging = v);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return DropTarget(
      onDragEntered: (_) => _setDragging(true),
      onDragExited: (_) => _setDragging(false),
      onDragDone: (details) {
        _setDragging(false);
        final paths = [for (final f in details.files) if (f.path.isNotEmpty) f.path];
        if (paths.isNotEmpty) unawaited(handleDesktopDrop(paths));
      },
      // 外壳里的 Stack 只有定位子组件，必须给撑满的约束，否则会缩成 0×0。
      child: Stack(fit: StackFit.expand, children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _dragging ? 1 : 0,
              duration: MuseloMotion.of(context, MuseloMotion.fast),
              child: ColoredBox(
                color: tokens.scrim,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: tokens.accent, width: 2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 1)),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 24, offset: const Offset(0, 8))],
                        ),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(CupertinoIcons.music_note_list, size: 32, color: tokens.accent),
                          const SizedBox(height: 10),
                          DesktopText(context.t('desktop_drop_title'), size: 15, fontWeight: MuseloType.semibold, color: tokens.label),
                          const SizedBox(height: 4),
                          DesktopText(context.t('desktop_drop_hint'), size: 12, color: tokens.labelSecondary),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
