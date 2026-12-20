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

class ReadOptions {
  final String title;
  final bool dirOnly;
  final List<String>? filter;
  const ReadOptions({required this.title, this.dirOnly = false, this.filter});
}

/// 系统文件选择器（对应 selectFile({extTypes, toPath})）：将文件复制到 toPath 下并返回新路径
Future<String?> selectFile({List<String>? extTypes, required String toPath}) async {
  final result = await selectDocument(extTypes: extTypes, toPath: toPath);
  return result == null ? null : result['data'] as String;
}

class MuseloChoosePath extends StatefulWidget {
  final void Function(String path) onConfirm;
  const MuseloChoosePath({super.key, required this.onConfirm});
  @override
  State<MuseloChoosePath> createState() => MuseloChoosePathState();
}

class MuseloChoosePathState extends State<MuseloChoosePath> {
  final _listKey = GlobalKey<ChoosePathListState>();
  /// 已被拒绝且系统不再询问：只能说明情况，不再提供「同意」。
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
    // 用户自己选了不同意：不再额外弹「已取消」
    if (_deny || r != 1) return;
    _handleTipsConfirm();
  }

  void show(ReadOptions options) {
    // 桌面版一律用系统文件对话框（没有存储权限的概念，应用内目录浏览也不合鼠标操作）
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
          // 选的文件类型不对：用警告框说明（iOS 没有 toast）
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
      if (mounted) setState(() => _deny = result == null);
      if (result == true) {
        _listKey.currentState?.show(_readOptions.title, '', _readOptions.dirOnly, _readOptions.filter);
      } else {
        // 系统权限框里拒绝了：说明这个功能因此不能用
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
