import 'package:flutter/widgets.dart';

import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import 'modal.dart';

/// 「打开歌单」：输入歌单链接或 id 后推入歌单详情页。本身只渲染面板。
class OpenList extends StatefulWidget {
  const OpenList({super.key});
  @override
  State<OpenList> createState() => OpenListState();
}

class OpenListState extends State<OpenList> {
  final _modalKey = GlobalKey<OpenListModalState>();
  String _source = 'kw';

  /// 记录当前平台，作为面板的默认平台。
  void setInfo(String source) => _source = source;

  /// 弹出「打开歌单」面板（来自顶栏「⋯」菜单）。
  void open() => _modalKey.currentState?.show(_source);

  void _handleOpenSonglist(String id, String source) {
    navigations.pushSonglistDetailScreen(commonState.componentIds['home'], {
      'play_count': null,
      'id': id,
      'author': '',
      'name': '',
      'img': null,
      'desc': null,
      'source': source,
    });
  }

  @override
  Widget build(BuildContext context) {
    return OpenListModal(key: _modalKey, onOpenId: _handleOpenSonglist);
  }
}
