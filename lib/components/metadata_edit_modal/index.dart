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

/// 本地音乐的元数据编辑 sheet：歌曲名、歌手、专辑、封面与内嵌歌词。
///
/// 外部通过 [MetadataEditModalState.show] 传入文件路径打开；保存时只写回有改动的部分，成功后调用 [onUpdate]。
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

  /// 歌曲名是否为空：为空时表单就地显示红色说明并禁用「保存」，不再另弹提示。
  bool _nameEmpty = false;

  /// 打开 sheet 并并行读取元数据、封面和歌词，读完后填入表单。封面 / 歌词读取失败按空值处理。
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

  /// 打开编辑器的入口，参数为音乐文件路径。
  ///
  /// 返回的闭包捕获的是上次 build 时的可见状态：已显示时直接重新加载，否则先挂载 sheet，下一帧再加载。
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

  /// 保存表单：分别比较文本字段、封面、歌词，只写回变化的部分；临时目录里的封面写入后删除。
  /// 歌曲名为空时不保存。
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
      // 保存失败时 sheet 保持打开、输入全部保留：弹警告框说明未保存，用户再点一次即可重试。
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
      // 表单含有输入，禁止点背景 / 下拉关闭，只能点「取消」放弃，避免误关丢失修改。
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
