import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

import '../../../../lang/i18n.dart';
import '../../../../config/legacy_values.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/fs.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart' show legacyString;
import '../../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../../utils/pixel_ratio.dart';
import '../../../../utils/tools.dart';
import '../../confirm_alert.dart';
import '../../input.dart';
import '../../text.dart';
import 'list_item.dart';
import '../../../../theme/tokens/tokens.dart';

final _filterFileName = RegExp(r'[\\/:*?#"<>|]');

class NewFolderModal extends StatefulWidget {
  final Future<List<PathItem>> Function(String dir) onRefreshDir;
  const NewFolderModal({super.key, required this.onRefreshDir});
  @override
  State<NewFolderModal> createState() => NewFolderModalState();
}

class NewFolderModalState extends State<NewFolderModal> {
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();
  final _nameInputKey = GlobalKey<_NameInputState>();

  String _path = '';

  void show(String path) {
    _path = path;
    _alertKey.currentState?.setVisible(true);
    requestAnimationFrame(() {
      Timer(
        const Duration(milliseconds: 300),
        () => _nameInputKey.currentState?.focus(),
      );
    });
  }

  void _handleHide() => _nameInputKey.currentState?.setName('');

  void _handleConfirm(Future<List<PathItem>> Function(String) onRefreshDir) {
    final text = _nameInputKey.currentState?.getText() ?? '';
    if (text.isEmpty) return;
    if (_filterFileName.hasMatch(text)) {
      toast(i18n.t('create_new_folder_error_tip'), 'long');
      return;
    }
    final newPath = '$_path/$text';
    mkdir(newPath)
        .then((_) {
          onRefreshDir(_path).then((list) {
            for (final item in list) {
              if (item.name == text) {
                onRefreshDir(item.path);
                break;
              }
            }
          });
          _nameInputKey.currentState?.setName('');
        })
        .catchError((Object err) {
          toast('Create failed: ${_errorMessage(err)}');
        });
    _alertKey.currentState?.setVisible(false);
  }

  @override
  Widget build(BuildContext context) {
    final onRefreshDir = widget.onRefreshDir;
    return MuseloConfirmAlert(
      key: _alertKey,
      onHide: _handleHide,
      onConfirm: () => _handleConfirm(onRefreshDir),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: scaleSizeH(5)),
            child: MuseloText(context.t('create_new_folder')),
          ),
          _NameInput(key: _nameInputKey),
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

class _NameInput extends StatefulWidget {
  const _NameInput({super.key});

  @override
  State<_NameInput> createState() => _NameInputState();
}

class _NameInputState extends State<_NameInput> {
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  String _renderedText = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() => setState(() {});

  void setName(String name) {
    if (_controller.text != name) _controller.text = name;
  }

  String getText() => legacyTrim(_renderedText);
  void focus() => _inputKey.currentState?.focus();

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
      key: _inputKey,
      placeholder: context.t('create_new_folder_tip'),
      controller: _controller,
      minWidth: scaleSizeW(240),
      borderRadius: BorderRadius.circular(MuseloRadius.scaled(4)),
      backgroundColor: context.theme.tokens.inputFill,
    );
  }
}
