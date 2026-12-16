import 'package:flutter/widgets.dart';

import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import 'modal.dart';

class OpenList extends StatefulWidget {
  const OpenList({super.key});
  @override
  State<OpenList> createState() => OpenListState();
}

class OpenListState extends State<OpenList> {
  final _modalKey = GlobalKey<OpenListModalState>();
  String _source = 'kw';

  void setInfo(String source) => _source = source;

  /// 弹出「打开歌单」面板（顶栏的链接按钮）。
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
