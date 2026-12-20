import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../utils/common.dart';
import '../../utils/fs.dart';
import '../../utils/local_media_metadata.dart';
import '../../utils/log.dart';
import '../../utils/legacy_string.dart' show legacyString;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/tools.dart';
import '../common/form_sheet.dart';
import '../common/modal.dart';
import '../ios/ios_theme.dart';
import 'metadata_form.dart';
import '../../utils/frame.dart';
import '../../theme/tokens/tokens.dart';

export 'metadata_form.dart' show Metadata;

class MetadataEditModal extends StatefulWidget {
  final void Function(Metadata info) onUpdate;
  const MetadataEditModal({super.key, required this.onUpdate});
  @override
  State<MetadataEditModal> createState() => MetadataEditModalState();
}

class MetadataEditModalState extends State<MetadataEditModal> {
  final _alertKey = GlobalKey<MuseloFormSheetState>();
  final _formKey = GlobalKey<MetadataFormState>();
  String _filePath = '';
  Metadata _metadata = Metadata();
  bool _visible = false;
  bool _renderedVisible = false;
  bool _processing = false;

  /// 歌曲名为空：表单里就地显示红色说明，并禁用「保存」（不再弹提示）。
  bool _nameEmpty = false;

  void _handleShow(String filePath) {
    _alertKey.currentState?.setVisible(true);
    Future.wait<dynamic>([
      readMetadata(filePath),
      readPic(filePath).catchError((_) => ''),
      readLyric(filePath, false).catchError((_) => ''),
    ], eagerError: true).then((r) {
      final m = r[0] as Map?;
      if (m == null || !mounted) return;
      _metadata = Metadata(
        name: m['name']?.toString() ?? '',
        singer: m['singer']?.toString() ?? '',
        albumName: m['albumName']?.toString() ?? '',
        pic: r[1] as String? ?? '',
        interval: formatPlayTime2((m['interval'] as num?) ?? 0),
        lyric: r[2] as String? ?? '',
      );
      requestAnimationFrameWhenMounted(_formKey, () => _formKey.currentState?.setForm(filePath, _metadata));
    });
  }

  void Function(String path) get show {
    final visible = _renderedVisible;
    return (path) {
      _filePath = path;
      if (visible) {
        _handleShow(path);
      } else {
        if (mounted) setState(() => _visible = true);
        requestAnimationFrameWhenMounted(_alertKey, () => _handleShow(path));
      }
    };
  }

  Future<void> _handleUpdate(void Function(Metadata) onUpdate) async {
    final form = _formKey.currentState;
    if (form == null) return;
    final m = form.getForm();
    if (m.name.isEmpty) return;
    setState(() => _processing = true);
    var isUpdated = false;
    try {
      if (m.name != _metadata.name || m.singer != _metadata.singer || m.albumName != _metadata.albumName) {
        isUpdated = true;
        await writeMetadata(_filePath, {'name': m.name, 'singer': m.singer, 'albumName': m.albumName});
      }
      if (m.pic != _metadata.pic) {
        isUpdated = true;
        await writePic(_filePath, m.pic);
        if (m.pic.startsWith(tempFilePath)) unlink(m.pic);
      }
      if (m.lyric != _metadata.lyric) {
        isUpdated = true;
        await writeLyric(_filePath, m.lyric);
      }
    } catch (err) {
      final message = err is PlatformException
          ? err.message
          : err is FileSystemException
              ? err.message
              : legacyProperty(err, 'message');
      log.error('save ($_filePath) metadata failed: \n${legacyString(message)}');
      // sheet 保持打开、输入都还在：警告框说明没保存成功，重试只需再点一次
      if (mounted) setState(() => _processing = false);
      await showFailureAlert(
        i18n.t('metadata_edit_modal_failed_title'),
        message: i18n.t('metadata_edit_modal_failed'),
        onRetry: mounted ? () => _handleUpdate(onUpdate) : null,
      );
      return;
    } finally {
      if (mounted) setState(() => _processing = false);
    }
    if (isUpdated) toast(i18n.t('metadata_edit_modal_success'), 'long');
    _alertKey.currentState?.setVisible(false);
    onUpdate(m);
  }

  @override
  Widget build(BuildContext context) {
    _renderedVisible = _visible;
    final onUpdate = widget.onUpdate;
    if (!_visible) return const SizedBox.shrink();
    return MuseloFormSheet(
      key: _alertKey,
      title: context.t('metadata_edit_modal_title'),
      confirmText: _processing ? context.t('metadata_edit_modal_processing') : context.t('metadata_edit_modal_confirm'),
      onConfirm: _processing || _nameEmpty ? null : () => _handleUpdate(onUpdate),
      // 表单里有输入：只能点「取消」放弃，避免下拉误关丢掉修改
      bgHide: false,
      child: MuseloStopTap(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(IosMetrics.rowInset, MuseloSpace.sm, IosMetrics.rowInset, MuseloSpace.md),
          child: Center(
            child: MetadataForm(
              key: _formKey,
              onNameChanged: (name) {
                final empty = name.trim().isEmpty;
                if (empty != _nameEmpty && mounted) setState(() => _nameEmpty = empty);
              },
            ),
          ),
        ),
      ),
    );
  }
}
