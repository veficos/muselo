import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../core/music/local.dart';
import '../../lang/i18n.dart';
import '../../config/legacy_values.dart';
import '../../store/setting/state.dart';
import '../../theme/theme.dart';
import '../../utils/fs.dart';
import '../../utils/log.dart';
import '../../utils/lrc_tools.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import 'input_item.dart';
import 'parse_name.dart';
import 'pic_item.dart';
import 'text_area_item.dart';
import '../../theme/tokens/tokens.dart';

/// 元数据表单的数据快照。[interval] 为格式化后的时长文本，[pic] 为图片路径或 URL。
class Metadata {
  String name;
  String singer;
  String albumName;
  String pic;
  String lyric;
  String interval;
  Metadata({this.name = '', this.singer = '', this.albumName = '', this.pic = '', this.lyric = '', this.interval = ''});
  Metadata copy() => Metadata(name: name, singer: singer, albumName: albumName, pic: pic, lyric: lyric, interval: interval);
}

/// 正在在线匹配封面 / 歌词的文件路径，防止对同一文件重复发起匹配（跨表单实例共享）。
final _matchingPic = <String>{};
final _matchingLrc = <String>{};

/// 元数据编辑表单本体，由 [MetadataEditModal] 通过 [MetadataFormState.setForm] 填充、[MetadataFormState.getForm] 读取。
class MetadataForm extends StatefulWidget {
  /// 歌曲名变化时回调，外层据此在歌曲名为空时禁用「保存」。
  final ValueChanged<String>? onNameChanged;
  const MetadataForm({super.key, this.onNameChanged});
  @override
  State<MetadataForm> createState() => MetadataFormState();
}

class MetadataFormState extends State<MetadataForm> {
  String? _fileName = '';
  String _filePath = '';
  Metadata _data = Metadata();
  late Metadata _renderedData = _data;
  (String, String, String, String)? _matchDependencies;
  late VoidCallback _matchPic;
  late VoidCallback _matchLyric;

  /// 载入 [path] 对应文件的元数据，并异步读取文件名用于展示与「从文件名解析」。
  void setForm(String path, Metadata data) {
    _filePath = path;
    stat(path).then((info) {
      if (mounted) setState(() => _fileName = info.name);
    });
    if (mounted) setState(() => _data = data);
    widget.onNameChanged?.call(data.name);
  }

  /// 读取当前表单内容（取上次 build 时的数据）；名称、歌手、专辑会去掉首尾空白。
  Metadata Function() get getForm {
    final data = _renderedData;
    return () => data.copy()
      ..name = legacyTrim(data.name)
      ..singer = legacyTrim(data.singer)
      ..albumName = legacyTrim(data.albumName);
  }

  void _updateData(void Function(Metadata) update) {
    if (!mounted) return;
    final prevName = _data.name;
    setState(() {
      final next = _data.copy();
      update(next);
      _data = next;
    });
    if (_data.name != prevName) widget.onNameChanged?.call(_data.name);
  }

  /// 文本字段最多 150 个字符。
  String _limit(String s) => s.length > 150 ? s.substring(0, 150) : s;

  /// 把表单数据包装成在线匹配接口需要的本地音乐信息结构。
  Map<String, dynamic> _localMusicInfo(String path, Metadata data) => {
        'id': path,
        'interval': data.interval,
        'meta': {'albumName': data.albumName, 'ext': '', 'filePath': path, 'songId': path},
        'name': data.name,
        'singer': data.singer,
        'source': 'local',
      };

  /// 在线匹配封面：下载到临时目录后填入封面栏。期间若切换了文件或表单已销毁，结果直接丢弃。
  void _handleOnlineMatchPic(Metadata data) {
    final path = _filePath;
    if (_matchingPic.contains(path)) return;
    _matchingPic.add(path);
    getPicUrl(musicInfo: _localMusicInfo(path, data), skipFilePic: true, isRefresh: false).then((pic) async {
      if (!mounted || path != _filePath) return;
      var ext = pic.split('?')[0];
      ext = ext.substring(ext.lastIndexOf('.') + 1);
      // 截出的扩展名过长说明 URL 不带正常扩展名，统一按 jpeg 保存。
      if (ext.length > 5) ext = 'jpeg';
      await mkdir(tempFilePath);
      final picPath = '$tempFilePath/${Random().nextDouble().toString().substring(5)}.$ext';
      await downloadFile(pic, picPath, connectionTimeout: 10000, readTimeout: 10000).promise;
      if (!mounted || path != _filePath) return;
      // 匹配到的封面就地显示在封面栏，不再弹成功提示。
      _updateData((data) => data.pic = picPath);
    }).catchError((Object err) {
      log.warn('match pic online failed: $err');
      if (!mounted || path != _filePath) return;
      // 用户主动点了「在线匹配」却没有结果：用警告框说明，并提供重试。
      showFailureAlert(i18n.t('metadata_edit_modal_form_match_pic_failed'), message: i18n.t('metadata_edit_modal_form_match_failed_tip'), onRetry: () => _handleOnlineMatchPic(data));
    }).whenComplete(() => _matchingPic.remove(path));
  }

  /// 在线匹配歌词，按当前「显示翻译 / 罗马音」设置合成 LRC 后填入歌词栏；失败时同样弹可重试的警告框。
  void _handleOnlineMatchLyric(Metadata data) {
    final path = _filePath;
    if (_matchingLrc.contains(path)) return;
    _matchingLrc.add(path);
    getLyricInfo(musicInfo: _localMusicInfo(path, data), skipFileLyric: true, isRefresh: false).then((lrcData) {
      if (!mounted || path != _filePath) return;
      // 匹配到的歌词就地填进歌词栏，不再弹成功提示。
      _updateData((data) => data.lyric = buildLyrics(
            lrcData,
            true,
            legacyTruthy(settingState.setting['player.isShowLyricTranslation']),
            legacyTruthy(settingState.setting['player.isShowLyricRoma']),
          ));
    }).catchError((Object err) {
      log.warn('match lyric online failed: $err');
      if (!mounted || path != _filePath) return;
      showFailureAlert(i18n.t('metadata_edit_modal_form_match_lyric_failed'), message: i18n.t('metadata_edit_modal_form_match_failed_tip'), onRetry: () => _handleOnlineMatchLyric(data));
    }).whenComplete(() => _matchingLrc.remove(path));
  }

  @override
  Widget build(BuildContext context) {
    _renderedData = _data;
    // 匹配回调按当前名称 / 歌手 / 专辑 / 语言缓存，依赖不变时保持同一实例，避免子项无谓重建。
    final dependencies = (_data.albumName, _data.name, _data.singer, I18nScope.of(context).locale);
    if (_matchDependencies != dependencies) {
      _matchDependencies = dependencies;
      final data = _data;
      _matchPic = () => _handleOnlineMatchPic(data);
      _matchLyric = () => _handleOnlineMatchLyric(data);
    }
    final theme = context.theme;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scaleSizeW(360)),
      child: SizedBox(
        width: scaleSizeW(360),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MetadataTextAreaItem(value: _fileName, label: context.t('metadata_edit_modal_file_name'), numberOfLines: 2, height: scaleSizeH(60), color: theme.tokens.accent),
          MetadataInputItem(
            value: _data.name,
            label: context.t('metadata_edit_modal_form_name'),
            onChanged: (v) => _updateData((data) => data.name = _limit(v)),
            // 歌曲名必填：清空后在输入框下方用红色脚注说明；表单尚未载入文件时不提示。
            errorText: _filePath.isNotEmpty && legacyTrim(_data.name).isEmpty ? context.t('metadata_edit_modal_tip') : null,
          ),
          MetadataInputItem(value: _data.singer, label: context.t('metadata_edit_modal_form_singer'), onChanged: (v) => _updateData((data) => data.singer = _limit(v))),
          MetadataParseName(
            fileName: _fileName,
            onNameChanged: (v) => _updateData((data) => data.name = _limit(v)),
            onSingerChanged: (v) => _updateData((data) => data.singer = _limit(v)),
          ),
          MetadataInputItem(value: _data.albumName, label: context.t('metadata_edit_modal_form_album_name'), onChanged: (v) => _updateData((data) => data.albumName = _limit(v))),
          MetadataPicItem(value: _data.pic, label: context.t('metadata_edit_modal_form_pic'), onOnlineMatch: _matchPic, onChanged: (v) => _updateData((data) => data.pic = v)),
          MetadataTextAreaItem(
            value: _data.lyric,
            label: context.t('metadata_edit_modal_form_lyric'),
            onOnlineMatch: _matchLyric,
            onChanged: (v) => _updateData((data) => data.lyric = v),
            numberOfLines: 6,
          ),
        ]),
      ),
    );
  }
}
