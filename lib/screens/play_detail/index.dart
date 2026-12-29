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

/// 请求下一次打开的播放详情页（竖屏）直接显示歌词页。一次性标记，由下一个创建的详情页消费并清除。
/// 首页迷你播放器点击时调用；其他入口（播放栏、启动恢复等）仍默认打开封面页。
void requestPlayDetailLyricPage() => _openLyricPending = true;

/// 播放详情页入口：按横竖屏选择 [Horizontal] 或 [Vertical]，并在首帧布局后登记组件 id。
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
