import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../core/music/local.dart';
import '../../lang/i18n.dart';
import '../../config/legacy_values.dart';
import '../../store/setting/state.dart';
import '../../theme/theme.dart';
import '../../utils/fs.dart';
import '../../utils/lrc_tools.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import 'input_item.dart';
import 'parse_name.dart';
import 'pic_item.dart';
import 'text_area_item.dart';
import '../../theme/tokens/tokens.dart';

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

final _matchingPic = <String>{};
final _matchingLrc = <String>{};

class MetadataForm extends StatefulWidget {
  const MetadataForm({super.key});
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

  void setForm(String path, Metadata data) {
    _filePath = path;
    stat(path).then((info) {
      if (mounted) setState(() => _fileName = info.name);
    });
    if (mounted) setState(() => _data = data);
  }

  Metadata Function() get getForm {
    final data = _renderedData;
    return () => data.copy()
      ..name = legacyTrim(data.name)
      ..singer = legacyTrim(data.singer)
      ..albumName = legacyTrim(data.albumName);
  }

  void _updateData(void Function(Metadata) update) {
    if (!mounted) return;
    setState(() {
      final next = _data.copy();
      update(next);
      _data = next;
    });
  }

  String _limit(String s) => s.length > 150 ? s.substring(0, 150) : s;

  Map<String, dynamic> _localMusicInfo(String path, Metadata data) => {
        'id': path,
        'interval': data.interval,
        'meta': {'albumName': data.albumName, 'ext': '', 'filePath': path, 'songId': path},
        'name': data.name,
        'singer': data.singer,
        'source': 'local',
      };

  void _handleOnlineMatchPic(Metadata data) {
    final path = _filePath;
    if (_matchingPic.contains(path)) return;
    _matchingPic.add(path);
    getPicUrl(musicInfo: _localMusicInfo(path, data), skipFilePic: true, isRefresh: false).then((pic) async {
      if (!mounted || path != _filePath) return;
      var ext = pic.split('?')[0];
      ext = ext.substring(ext.lastIndexOf('.') + 1);
      if (ext.length > 5) ext = 'jpeg';
      await mkdir(tempFilePath);
      final picPath = '$tempFilePath/${Random().nextDouble().toString().substring(5)}.$ext';
      await downloadFile(pic, picPath, connectionTimeout: 10000, readTimeout: 10000).promise;
      if (!mounted || path != _filePath) return;
      toast(i18n.t('metadata_edit_modal_form_match_pic_success'));
      _updateData((data) => data.pic = picPath);
    }).catchError((Object err) {
      // ignore: avoid_print
      print(err);
      if (!mounted || path != _filePath) return;
      toast(i18n.t('metadata_edit_modal_form_match_pic_failed'));
    }).whenComplete(() => _matchingPic.remove(path));
  }

  void _handleOnlineMatchLyric(Metadata data) {
    final path = _filePath;
    if (_matchingLrc.contains(path)) return;
    _matchingLrc.add(path);
    getLyricInfo(musicInfo: _localMusicInfo(path, data), skipFileLyric: true, isRefresh: false).then((lrcData) {
      if (!mounted || path != _filePath) return;
      toast(i18n.t('metadata_edit_modal_form_match_lyric_success'));
      _updateData((data) => data.lyric = buildLyrics(
            lrcData,
            true,
            legacyTruthy(settingState.setting['player.isShowLyricTranslation']),
            legacyTruthy(settingState.setting['player.isShowLyricRoma']),
          ));
    }).catchError((Object _) {
      if (!mounted || path != _filePath) return;
      toast(i18n.t('metadata_edit_modal_form_match_lyric_failed'));
    }).whenComplete(() => _matchingLrc.remove(path));
  }

  @override
  Widget build(BuildContext context) {
    _renderedData = _data;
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
          MetadataInputItem(value: _data.name, label: context.t('metadata_edit_modal_form_name'), onChanged: (v) => _updateData((data) => data.name = _limit(v))),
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
