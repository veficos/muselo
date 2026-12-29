import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/widgets.dart';

import '../../../lang/i18n.dart';

import '../../../theme/theme.dart';
import '../../../utils/common.dart';
import '../../../utils/fs.dart';
import '../../../utils/log.dart';
import '../../../utils/legacy_string.dart' show legacyString;
import '../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../utils/tools.dart';
import '../modal.dart';
import 'components/footer.dart';
import 'components/header.dart';
import 'components/list_item.dart';
import 'components/main.dart';
import '../../../theme/tokens/tokens.dart';

// 进入子目录时记下「子路径 → 父路径」，用于「..」返回；SAF 等路径无法靠字符串推出父级。
final _parentDirInfo = <String, String>{};
// 目录列表缓存，键含路径、dirOnly 与过滤条件；刷新时绕过。
final _caches = <String, List<PathItem>>{};

/// 读取目录并转成 [PathItem]：按扩展名过滤文件，按名称稳定排序后目录在前、文件在后。
/// [dirOnly] 时文件项置为 disabled。
Future<List<PathItem>> _handleReadDir(String path, bool dirOnly, List<String>? filter, [bool isRefresh = false]) async {
  final filterRxp = filter != null && filter.isNotEmpty ? RegExp('\\.(${filter.join('|')})\$', caseSensitive: false) : null;
  final cacheKey = '${path}_${dirOnly}_${filter?.join(',') ?? 'null'}';
  if (!isRefresh && _caches.containsKey(cacheKey)) return _caches[cacheKey]!;
  final paths = await readDir(path);
  var list = <PathItem>[];
  for (final p in paths) {
    if (filterRxp != null && p.isFile && !filterRxp.hasMatch(p.name)) continue;
    list.add(PathItem(
      name: p.name,
      path: p.path,
      mtime: DateTime.fromMillisecondsSinceEpoch(p.lastModified),
      isDir: p.isDirectory,
      sizeText: p.isDirectory ? '' : sizeFormate(p.size),
      disabled: dirOnly && p.isFile,
    ));
  }
  mergeSort(list, compare: (a, b) => a.name.compareTo(b.name));
  list = [...list.where((i) => i.isDir), ...list.where((i) => !i.isDir)];
  _caches[cacheKey] = list;
  return list;
}

/// 应用内的目录浏览弹层（顶栏 + 列表 + 底栏），由 [ChoosePathListState.show] / [ChoosePathListState.hide] 控制显隐。
/// 选择目录模式下点「确定」回调当前目录；选择文件模式下点中文件即回调该文件路径。
class ChoosePathList extends StatefulWidget {
  final void Function(String path) onConfirm;
  final VoidCallback? onHide;
  const ChoosePathList({super.key, required this.onConfirm, this.onHide});
  @override
  State<ChoosePathList> createState() => ChoosePathListState();
}

typedef _ReadDirectory = Future<List<PathItem>> Function(
  String path, bool dirOnly, List<String>? filter, [bool isRefresh, bool isOpen]);

class ChoosePathListState extends State<ChoosePathList> {
  final _modalKey = GlobalKey<MuseloModalState>();
  String _path = '';
  List<PathItem> _list = [];
  bool _isReading = false;
  String _title = '';
  bool _dirOnly = false;
  List<String>? _filter;
  late _ReadDirectory _readDir;

  /// 打开弹层并读取 [dir]（为空时从外部存储根目录开始）。
  void show(String title, [String dir = '', bool dirOnly = false, List<String>? filter]) {
    _title = title;
    _dirOnly = dirOnly;
    _filter = filter;
    _modalKey.currentState?.setVisible(true);
    _readDir(dir.isNotEmpty ? dir : externalStorageDirectoryPath, dirOnly, filter);
  }

  void hide() => _modalKey.currentState?.setVisible(false);

  @override
  Widget build(BuildContext context) {
    final path = _path;
    final list = _list;
    final isReading = _isReading;
    final title = _title;
    final dirOnly = _dirOnly;
    final onConfirm = widget.onConfirm;
    final onHide = widget.onHide;

    Future<List<PathItem>> readDirectory(String newPath, bool dirOnly,
        List<String>? filter, [bool isRefresh = false, bool isOpen = false]) async {
      // 同一时间只允许一次读取，读取中的重复请求直接返回空列表。
      if (isReading) return [];
      if (mounted) setState(() => _isReading = true);
      try {
        final result = await _handleReadDir(newPath, dirOnly, filter, isRefresh);
        if (!mounted) return [];
        // isOpen 表示切换到了新的根位置，不记录父级关系。
        if (!isOpen && newPath != path && newPath.startsWith(path)) {
          _parentDirInfo[newPath] = path;
        }
        setState(() {
          _list = result;
          _path = newPath;
        });
        return result;
      } catch (err) {
        final message = err is PlatformException
            ? err.message
            : err is FileSystemException
                ? err.message
                : legacyProperty(err, 'message');
        // 系统错误信息写日志；警告框用平实的话说明打不开及可能原因。
        log.warn('read dir ($newPath) failed: ${legacyString(message)}');
        showFailureAlert(i18n.t('storage_read_dir_failed'), message: i18n.t('storage_read_dir_failed_tip'));
        return [];
      } finally {
        if (mounted) setState(() => _isReading = false);
      }
    }
    _readDir = readDirectory;

    void onSetPath(PathItem info) {
      if (info.isDir) {
        readDirectory(info.path, _dirOnly, _filter);
      } else {
        onConfirm(info.path);
      }
    }

    void toParentDir() {
      final parentPath = _parentDirInfo[path];
      if (parentPath != null && parentPath.isNotEmpty) {
        readDirectory(parentPath, _dirOnly, _filter);
      } else {
        showFailureAlert(i18n.t('storage_permission_denied'), message: i18n.t('storage_read_dir_failed_tip'));
      }
    }

    return MuseloModal(
      key: _modalKey,
      bgHide: false,
      child: Builder(builder: (context) {
        return MuseloStopTap(
          child: ColoredBox(
            color: context.theme.tokens.background,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ChoosePathHeader(
                title: title,
                path: path,
                onRefreshDir: (p) => readDirectory(p, _dirOnly, _filter, true),
                onOpenDir: (p) => readDirectory(p, _dirOnly, _filter, false, true),
              ),
              Expanded(child: ChoosePathMain(list: list, loading: isReading, onSetPath: onSetPath, toParentDir: toParentDir)),
              ChoosePathFooter(
                dirOnly: dirOnly,
                onConfirm: () {
                  if (path.isEmpty) return;
                  onConfirm(path);
                },
                onHide: () {
                  hide();
                  onHide?.call();
                },
              ),
            ]),
          ),
        );
      }),
    );
  }
}
