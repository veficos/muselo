import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../components/section.dart';
import '../other/dislike_list.dart';
import '../search/index.dart';
import 'add_music_location_type.dart';
import 'is_click_play_list.dart';
import 'is_show_album_name.dart';
import 'is_show_file_name.dart';
import 'is_show_interval.dart';

/// 「搜索与列表」：列表显示与添加位置、搜索、不喜欢的歌曲规则。
class List extends StatelessWidget {
  const List({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Section(title: context.t('setting_list'), children: const [
        IsClickPlayList(),
        IsShowAlbumName(),
        IsShowInterval(),
        AddMusicLocationType(),
        IsShowFileName(),
      ]),
      const Search(),
      const DislikeList(),
    ]);
  }
}
