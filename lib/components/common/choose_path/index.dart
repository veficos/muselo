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
import '../confirm_alert.dart';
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
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();
  bool _deny = false;
  ReadOptions _readOptions = const ReadOptions(title: '');

  Future<void> _handleOpenExternalStorage(ReadOptions options) async {
    final isGranted = await checkStoragePermissions();
    _readOptions = options;
    if (isGranted) {
      _listKey.currentState?.show(options.title, '', options.dirOnly, options.filter);
    } else {
      _alertKey.currentState?.setVisible(true);
    }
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
          toast(i18n.t('storage_file_no_match'), 'long');
          unlink(file);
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
          if (!confirm) {
            toast(i18n.t('disagree_tip'), 'long');
            return;
          }
          updateSetting({'common.useSystemFileSelector': false});
          _handleOpenExternalStorage(options);
        });
      });
    }
  }

  void _handleTipsConfirm() {
    _alertKey.currentState?.setVisible(false);
    requestStoragePermission().then((result) {
      if (mounted) setState(() => _deny = result == null);
      if (result == true) {
        _listKey.currentState?.show(_readOptions.title, '', _readOptions.dirOnly, _readOptions.filter);
      } else {
        toast(i18n.t('storage_permission_tip_disagree'), 'long');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      ChoosePathList(
        key: _listKey,
        onConfirm: (path) {
          _listKey.currentState?.hide();
          widget.onConfirm(path);
        },
      ),
      MuseloConfirmAlert(
        key: _alertKey,
        onCancel: () => toast(i18n.t('disagree_tip'), 'long'),
        onConfirm: _handleTipsConfirm,
        bgHide: false,
        closeBtn: false,
        showConfirm: !_deny,
        cancelText: context.t('disagree'),
        confirmText: context.t('agree'),
        text: context.t(_deny ? 'storage_permission_tip_disagree_ask_again' : 'storage_permission_tip_request'),
      ),
    ]);
  }
}
