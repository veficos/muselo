import 'package:flutter/widgets.dart';

import '../../components/common/status_bar.dart';
import '../../components/page_content.dart';
import '../../config/constant.dart';
import '../../core/common.dart';
import '../../utils/frame.dart';
import '../../utils/hooks/use_horizontal_mode.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

bool _openLyricPending = false;

/// 请求下一次打开的播放详情页（竖屏）直接停在歌词页。一次性：被下一个详情页消费。
/// 首页迷你播放器点击时调用；播放栏、启动恢复等其他入口仍默认打开封面页。
void requestPlayDetailLyricPage() => _openLyricPending = true;

class PlayDetail extends StatefulWidget {
  final String componentId;

  const PlayDetail({super.key, required this.componentId});
  @override
  State<PlayDetail> createState() => _PlayDetailState();
}

class _PlayDetailState extends State<PlayDetail> {
  late final bool _initialLyric;

  @override
  void initState() {
    super.initState();
    _initialLyric = _openLyricPending;
    _openLyricPending = false;
    final componentId = widget.componentId;
    requestLayoutFrame(() {
      if (mounted) setComponentId(ComponentIds.playDetail, componentId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PageContent(
      child: MuseloStatusBar(
        child: HorizontalModeBuilder(
          builder: (context, isHorizontalMode) => isHorizontalMode
              ? Horizontal(componentId: widget.componentId)
              : Vertical(componentId: widget.componentId, initialPage: _initialLyric ? 1 : 0),
        ),
      ),
    );
  }
}
