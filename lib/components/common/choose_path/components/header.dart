import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/material.dart';

import '../../../../store/common/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/fs.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../button.dart';
import '../../icon.dart';
import '../../modal.dart';
import '../../text.dart';
import '../../../../config/legacy_values.dart' show legacyTrim;
import '../../../../lang/i18n.dart';
import '../../../../utils/data.dart' show getOpenStoragePath, saveOpenStoragePath;
import '../../../../utils/log.dart';
import '../../../../utils/tools.dart' show showFailureAlert;
import '../../../ios/ios_alert.dart';
import '../../../ios/ios_text_prompt.dart';
import 'list_item.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../glass/glass.dart';

/// 路径选择器顶栏：标题与当前路径，右侧三个操作——打开其它存储位置、新建文件夹、刷新。
/// [onRefreshDir] 重新读取并显示某目录；[onOpenDir] 切换到新的根目录。
class ChoosePathHeader extends StatefulWidget {
  final String title;
  final String path;
  final Future<List<PathItem>> Function(String dir) onRefreshDir;
  final Future<List<PathItem>> Function(String dir) onOpenDir;
  const ChoosePathHeader({
    super.key,
    required this.title,
    required this.path,
    required this.onRefreshDir,
    required this.onOpenDir,
  });
  @override
  State<ChoosePathHeader> createState() => _ChoosePathHeaderState();
}

/// 文件夹名不允许包含的字符。
final _filterFileName = RegExp(r'[\\/:*?#"<>|]');

/// 手动输入的存储路径不允许包含的字符（允许路径分隔符 /）。
final _filterPath = RegExp(r'[\\:*?#"<>|]');

String _errorMessage(Object error) {
  if (error is PlatformException) return error.message ?? 'undefined';
  if (error is FileSystemException) return error.message;
  return '$error';
}

class _ChoosePathHeaderState extends State<ChoosePathHeader> {
  List<String> _storagePaths = [];

  /// 新建文件夹。路径选择器本身已是 sheet，不再叠一层 sheet，改用 iOS 文字输入弹框。
  /// 名称不合法时先用警告框说明，再带着原输入重新弹出；创建失败时说明原因并可重试。
  /// 创建成功后刷新当前目录并进入新文件夹。
  Future<void> _newFolder(String path, [String initial = '']) async {
    final input = await showIosTextPrompt(
      context: context,
      title: i18n.t('create_new_folder'),
      placeholder: i18n.t('create_new_folder_tip'),
      initialText: initial,
      confirmLabel: i18n.t('create_new_folder_confirm'),
    );
    if (input == null || !mounted) return;
    final name = legacyTrim(input);
    if (name.isEmpty) return;
    if (_filterFileName.hasMatch(name)) {
      await showIosAlert(context: context, title: i18n.t('create_new_folder_error_tip'), message: i18n.t('create_new_folder_error_chars'));
      if (mounted) await _newFolder(path, input);
      return;
    }
    try {
      await mkdir('$path/$name');
    } catch (err) {
      log.error('create folder ($path/$name) failed: ${_errorMessage(err)}');
      if (!mounted) return;
      await showFailureAlert(
        i18n.t('create_new_folder_failed'),
        message: i18n.t('create_new_folder_failed_tip'),
        context: context,
        onRetry: () => mounted ? _newFolder(path, input) : null,
      );
      return;
    }
    final list = await widget.onRefreshDir(path);
    for (final item in list) {
      if (item.name == name) {
        widget.onRefreshDir(item.path);
        break;
      }
    }
  }

  /// 打开其它存储位置。内容是「从几个位置中选一个」，用 iOS 操作列表而不是在 sheet 上再叠 sheet。
  /// 列出检测到的存储卡与已授权的文件夹，另有「输入路径…」「打开存储路径」「移除已授权的文件夹…」。
  Future<void> _openStorage() async {
    final storage = [..._storagePaths];
    final managed = await getManagedFolders();
    if (!mounted) return;
    final r = await showIosActionSheet(
      context: context,
      title: i18n.t('open_storage_sheet_title'),
      message: i18n.t(storage.isEmpty ? 'open_storage_sheet_not_found' : 'open_storage_sheet_tip'),
      actions: [
        for (final p in storage) IosAlertAction(p),
        for (final p in managed) IosAlertAction(p),
        IosAlertAction(i18n.t('open_storage_enter_path')),
        IosAlertAction(i18n.t('open_storage_select_path')),
        if (managed.isNotEmpty) IosAlertAction(i18n.t('open_storage_remove_folder'), destructive: true),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || !mounted) return;
    final paths = [...storage, ...managed];
    if (r < paths.length) return _openPath(paths[r]);
    switch (r - paths.length) {
      case 0:
        return _enterPath();
      case 1:
        return _selectManagedFolder();
      case 2 when managed.isNotEmpty:
        return _removeManagedFolder(managed);
    }
  }

  /// 手动输入存储路径（默认填上次打开的路径）。接受以 / 开头的绝对路径或 content:// URI；
  /// 不合法时说明后带着原输入重新弹出。
  Future<void> _enterPath([String? initial]) async {
    initial ??= await getOpenStoragePath() ?? '';
    if (!mounted) return;
    final input = await showIosTextPrompt(
      context: context,
      title: i18n.t('open_storage_enter_path'),
      message: i18n.t('open_storage_tip'),
      placeholder: '/storage/…',
      initialText: initial,
      keyboardType: TextInputType.url,
    );
    if (input == null || !mounted) return;
    final text = legacyTrim(input);
    if (text.isEmpty) return;
    if (!text.startsWith('content://') && (!text.startsWith('/') || _filterPath.hasMatch(text))) {
      await showIosAlert(context: context, title: i18n.t('open_storage_error_tip'), message: i18n.t('open_storage_error_detail'));
      if (mounted) await _enterPath(input);
      return;
    }
    await _openPath(text, retry: () => _enterPath(input));
  }

  /// 打开 [path]：先确认可读，打不开时用警告框说明（原始错误写入日志）。成功后记住该路径。
  Future<void> _openPath(String path, {Future<void> Function()? retry}) async {
    try {
      if (!(await stat(path)).canRead) {
        if (mounted) await showFailureAlert(i18n.t('storage_permission_denied'), message: i18n.t('storage_read_dir_failed_tip'), context: context, onRetry: retry);
        return;
      }
    } catch (err) {
      log.warn('open storage ($path) failed: ${_errorMessage(err)}');
      if (mounted) await showFailureAlert(i18n.t('storage_read_dir_failed'), message: i18n.t('storage_read_dir_failed_tip'), context: context, onRetry: retry);
      return;
    }
    saveOpenStoragePath(path);
    widget.onOpenDir(path);
  }

  void _selectManagedFolder() {
    selectManagedFolder(true).then((dir) {
      if (dir == null || !mounted) return;
      widget.onOpenDir(dir.path);
    }).catchError((Object err) {
      log.warn('select managed folder failed: ${_errorMessage(err)}');
      if (mounted) showFailureAlert(i18n.t('open_storage_select_managed_folder_failed_tip'), message: i18n.t('storage_read_dir_failed_tip'), context: context);
    });
  }

  /// 移除已授权的文件夹：再列一次，选中即移除（以红色显示）。
  Future<void> _removeManagedFolder(List<String> managed) async {
    final r = await showIosActionSheet(
      context: context,
      title: i18n.t('open_storage_remove_folder'),
      actions: [
        for (final p in managed) IosAlertAction(p, destructive: true),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || r < 0 || r >= managed.length) return;
    await removeManagedFolder(managed[r]);
  }

  @override
  void initState() {
    super.initState();
    _checkExternalStoragePath();
  }

  void _checkExternalStoragePath() {
    // 只保留可读的存储卡路径，异步填充，供下次打开操作列表时使用。
    _storagePaths = [];
    getExternalStoragePaths().then((paths) async {
      for (final p in paths) {
        try {
          if (!(await stat(p)).canRead) continue;
        } catch (_) {
          continue;
        }
        _storagePaths.add(p);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final path = widget.path;
    final onRefreshDir = widget.onRefreshDir;
    void refresh() {
      onRefreshDir(path);
      _checkExternalStoragePath();
    }

    Widget action(String icon, VoidCallback onPress) => MuseloTouchableOpacity(
      onPress: onPress,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: scaleSizeW(10)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: scaleSizeH(8),
            horizontal: scaleSizeW(6),
          ),
          child: MuseloIcon(icon, color: theme.tokens.accent, size: 22),
        ),
      ),
    );
    return StatusbarHeightBuilder(
      builder: (context, statusBarHeight) {
        return Stack(
          children: [
            MuseloStopTap(
              child: Container(
                height: scaleSizeH(50) + statusBarHeight,
                padding: EdgeInsetsDirectional.only(
                  top: statusBarHeight,
                  start: scaleSizeW(15),
                  end: scaleSizeW(15),
                ),
                decoration: BoxDecoration(
                  color: theme.tokens.background,
                  boxShadow: MuseloGlass.cardShadows(theme),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MuseloText(
                            widget.title,
                            color: theme.tokens.accent,
                            numberOfLines: 1,
                          ),
                          Padding(
                            padding: EdgeInsets.only(top: scaleSizeH(1)),
                            child: MuseloText(
                              widget.path,
                              color: theme.tokens.accent,
                              size: MuseloType.ptLabel,
                              numberOfLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    action('sd-card', _openStorage),
                    action('add_folder', () => _newFolder(path)),
                    action('available_updates', refresh),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
