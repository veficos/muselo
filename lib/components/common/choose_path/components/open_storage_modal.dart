import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

import '../../../../lang/i18n.dart';
import '../../../../config/legacy_values.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/data.dart';
import '../../../../utils/fs.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart' show legacyString;
import '../../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../../utils/pixel_ratio.dart';
import '../../../../utils/tools.dart';
import '../../button.dart';
import '../../button_primary.dart';
import '../../confirm_alert.dart';
import '../../input.dart';
import '../../icon.dart';
import '../../text.dart';
import 'list_item.dart';
import '../../../../theme/tokens/tokens.dart';

final _filterFileName = RegExp(r'[\\:*?#"<>|]');

class OpenStorageModal extends StatefulWidget {
  final Future<List<PathItem>> Function(String dir) onOpenDir;
  const OpenStorageModal({super.key, required this.onOpenDir});
  @override
  State<OpenStorageModal> createState() => OpenStorageModalState();
}

class OpenStorageModalState extends State<OpenStorageModal> {
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();
  List<String> _paths = [];
  List<String> _managedPaths = [];
  final _inputKey = GlobalKey<_PathInputState>();

  void show(List<String> paths) {
    setState(() => _paths = paths);
    _loadManagedPaths();
    _alertKey.currentState?.setVisible(true);
    requestAnimationFrameWhenMounted(_inputKey, () {
      getOpenStoragePath().then((path) {
        if (path != null && path.isNotEmpty) {
          _inputKey.currentState?.setPath(path);
        }
      });
    });
  }

  Future<void> _handleConfirm(
    Future<List<PathItem>> Function(String) onOpenDir,
  ) async {
    final text = _inputKey.currentState?.getText() ?? '';
    if (text.isNotEmpty) {
      if (!text.startsWith('content://') &&
          (!text.startsWith('/') || _filterFileName.hasMatch(text))) {
        toast(i18n.t('open_storage_error_tip'), 'long');
        return;
      }
      try {
        if (!(await stat(text)).canRead) {
          toast('Permission denied', 'long');
          return;
        }
      } catch (err) {
        toast('Open failed: ${_errorMessage(err)}', 'long');
        return;
      }
      onOpenDir(text);
    }
    saveOpenStoragePath(text);
    _alertKey.currentState?.setVisible(false);
  }

  Future<void> _loadManagedPaths() async {
    final paths = await getManagedFolders();
    if (mounted) setState(() => _managedPaths = paths);
  }

  Future<void> _removeManagedPath(String path) async {
    await removeManagedFolder(path);
    await _loadManagedPaths();
  }

  void _handleSelectStorage(Future<List<PathItem>> Function(String) onOpenDir) {
    selectManagedFolder(true)
        .then((dir) {
          if (dir == null || !mounted) return;
          onOpenDir(dir.path);
          _alertKey.currentState?.setVisible(false);
        })
        .catchError((Object err) {
          toast(
            i18n.t('open_storage_select_managed_folder_failed_tip', {
              'msg': _errorMessage(err),
            }),
          );
        });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final onOpenDir = widget.onOpenDir;
    return MuseloConfirmAlert(
      key: _alertKey,
      onConfirm: () => _handleConfirm(onOpenDir),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: scaleSizeH(5)),
            child: SizedBox(
              width: scaleSizeW(300),
              child: MuseloText(
                _paths.length > 1
                    ? context.t('open_storage_title')
                    : context.t('open_storage_not_found_title'),
              ),
            ),
          ),
          _PathInput(key: _inputKey),
          Padding(
            padding: EdgeInsets.symmetric(vertical: scaleSizeH(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final path in _paths)
                  MuseloButton(
                    padding: EdgeInsets.symmetric(
                      horizontal: scaleSizeW(5),
                      vertical: scaleSizeH(10),
                    ),
                    onPress: () => _inputKey.currentState?.setPath(path),
                    child: MuseloText(path, size: MuseloType.ptCaption),
                  ),
                for (final path in _managedPaths)
                  Row(
                    children: [
                      Expanded(
                        child: MuseloButton(
                          padding: EdgeInsets.symmetric(
                            horizontal: scaleSizeW(5),
                            vertical: scaleSizeH(10),
                          ),
                          onPress: () => _inputKey.currentState?.setPath(path),
                          child: MuseloText(path, size: MuseloType.ptCaption),
                        ),
                      ),
                      MuseloButton(
                        onPress: () => _removeManagedPath(path),
                        padding: EdgeInsets.all(scaleSizeW(10)),
                        child: MuseloIcon(
                          'close',
                          size: 12,
                          color: theme.tokens.labelSecondary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: scaleSizeH(10)),
            child: MuseloText(context.t('open_storage_select_path_tip'), size: MuseloType.ptCaption),
          ),
          MuseloButtonPrimary(
            size: 12,
            onPress: () => _handleSelectStorage(onOpenDir),
            text: context.t('open_storage_select_path'),
          ),
        ],
      ),
    );
  }
}

String _errorMessage(Object error) {
  if (error is PlatformException) return error.message ?? 'undefined';
  if (error is FileSystemException) return error.message;
  return legacyString(legacyProperty(error, 'message'));
}

class _PathInput extends StatefulWidget {
  const _PathInput({super.key});

  @override
  State<_PathInput> createState() => _PathInputState();
}

class _PathInputState extends State<_PathInput> {
  final _controller = TextEditingController();
  String _renderedText = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() => setState(() {});

  void setPath(String path) {
    if (_controller.text != path) _controller.text = path;
  }

  String getText() => legacyTrim(_renderedText);

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _renderedText = _controller.text;
    return MuseloInput(
      placeholder: context.t('open_storage_tip'),
      controller: _controller,
      multiline: true,
      numberOfLines: 3,
      minWidth: scaleSizeW(240),
      borderRadius: BorderRadius.circular(MuseloRadius.scaled(4)),
      backgroundColor: context.theme.tokens.inputFill,
    );
  }
}
