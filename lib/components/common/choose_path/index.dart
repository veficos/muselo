import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../core/common.dart';
import '../../../lang/i18n.dart';
import '../../../store/setting/state.dart';
import '../../../utils/fs.dart';
import '../../../utils/log.dart';
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../utils/legacy_string.dart' show legacyString;
import '../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../utils/tools.dart';
import '../../ios/ios_alert.dart';
import 'list.dart';

/// 一次选择请求的参数：[dirOnly] 为 true 时选择目录，否则选择文件；[filter] 是允许的扩展名（不含点）。
class ReadOptions {
  final String title;
  final bool dirOnly;
  final List<String>? filter;
  const ReadOptions({required this.title, this.dirOnly = false, this.filter});
}

/// 调起系统文件选择器（对应 selectFile({extTypes, toPath})），把选中的文件复制到 [toPath] 下并返回新路径；
/// 取消时返回 null。
Future<String?> selectFile({List<String>? extTypes, required String toPath}) async {
  final result = await selectDocument(extTypes: extTypes, toPath: toPath);
  return result == null ? null : result['data'] as String;
}

/// 文件 / 目录选择入口。通过 [MuseloChoosePathState.show] 发起一次选择，选定后回调 [onConfirm]。
///
/// 分流规则：桌面端选目录走系统对话框；移动端选目录，或未开启「使用系统文件选择器」时，走应用内目录浏览
/// （需存储权限）；其余情况走系统文件选择器，失败时可改回应用内浏览。
class MuseloChoosePath extends StatefulWidget {
  final void Function(String path) onConfirm;
  const MuseloChoosePath({super.key, required this.onConfirm});
  @override
  State<MuseloChoosePath> createState() => MuseloChoosePathState();
}

class MuseloChoosePathState extends State<MuseloChoosePath> {
  final _listKey = GlobalKey<ChoosePathListState>();
  /// 权限已被拒绝且系统不再弹框时为 true：只能说明情况，不再提供「同意」。
  bool _deny = false;
  ReadOptions _readOptions = const ReadOptions(title: '');

  Future<void> _handleOpenExternalStorage(ReadOptions options) async {
    final isGranted = await checkStoragePermissions();
    _readOptions = options;
    if (isGranted) {
      _listKey.currentState?.show(options.title, '', options.dirOnly, options.filter);
    } else {
      await _showPermissionPrompt();
    }
  }

  /// 存储权限说明：居中的 iOS 警告框（原先是底部 sheet + 并排胶囊按钮）。
  Future<void> _showPermissionPrompt() async {
    if (!mounted) return;
    final r = await showIosAlert(
      context: context,
      message: i18n.t(_deny ? 'storage_permission_tip_disagree_ask_again' : 'storage_permission_tip_request'),
      actions: _deny
          ? [IosAlertAction(i18n.t('ok'), cancel: true)]
          : [IosAlertAction(i18n.t('disagree'), cancel: true), IosAlertAction(i18n.t('agree'), preferred: true)],
    );
    // 用户自己点了「不同意」，不再额外提示「已取消」。
    if (_deny || r != 1) return;
    _handleTipsConfirm();
  }

  /// 按 [options] 发起一次选择，分流规则见类注释。
  void show(ReadOptions options) {
    // 桌面端一律用系统对话框：没有存储权限的概念，应用内目录浏览也不适合鼠标操作。
    if (isDesktopPlatform && options.dirOnly) {
      final onConfirm = widget.onConfirm;
      selectManagedFolder().then((dir) {
        if (dir != null && mounted) onConfirm(dir.path);
      });
      return;
    }
    if (!isDesktopPlatform && (!legacyTruthy(settingState.setting['common.useSystemFileSelector']) || options.dirOnly)) {
      _handleOpenExternalStorage(options);
    } else {
      final onConfirm = widget.onConfirm;
      selectFile(extTypes: options.filter, toPath: tempFilePath).then((file) {
        if (file == null || !mounted) return;
        if (options.filter != null && !options.filter!.any((ext) => file.toLowerCase().endsWith('.$ext'))) {
          unlink(file);
          // 文件类型不对：用警告框说明（iOS 风格没有 toast）。
          showFailureAlert(i18n.t('storage_file_no_match'), context: context);
          return;
        }
        onConfirm(file);
      }).catchError((Object err) {
        if (!mounted) return;
        final message = err is PlatformException
            ? err.message
            : err is FileSystemException
                ? err.message
                : legacyProperty(err, 'message');
        log.warn('open document failed: ${legacyString(message)}');
        confirmDialog(message: i18n.t('storage_file_no_select_file_failed_tip'), bgClose: false).then((confirm) {
          if (!confirm) return;
          updateSetting({'common.useSystemFileSelector': false});
          _handleOpenExternalStorage(options);
        });
      });
    }
  }

  void _handleTipsConfirm() {
    requestStoragePermission().then((result) {
      // result 为 null 表示被永久拒绝，之后只显示说明。
      if (mounted) setState(() => _deny = result == null);
      if (result == true) {
        _listKey.currentState?.show(_readOptions.title, '', _readOptions.dirOnly, _readOptions.filter);
      } else {
        // 在系统权限框里拒绝了：说明该功能因此无法使用。
        showFailureAlert(i18n.t('storage_permission_tip_disagree'));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ChoosePathList(
      key: _listKey,
      onConfirm: (path) {
        _listKey.currentState?.hide();
        widget.onConfirm(path);
      },
    );
  }
}
