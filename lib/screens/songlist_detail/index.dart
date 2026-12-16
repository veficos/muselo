import 'package:flutter/widgets.dart';

import '../../components/common/status_bar.dart';
import '../../components/glass/chrome_inset.dart';
import '../../components/page_content.dart';
import '../../config/constant.dart';
import '../../core/common.dart';
import '../../components/glass/glass.dart' show GlassLayer;
import '../../theme/tokens/tokens.dart';
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayer, HomeChromeMetrics, floatingMiniPlayerInset;
import 'music_list.dart';
import 'state.dart';
import '../../utils/frame.dart';

class SonglistDetail extends StatefulWidget {
  final String componentId;

  /// 歌单信息（Muselo ListInfoItem）
  final Map<String, dynamic> info;
  const SonglistDetail({super.key, required this.componentId, required this.info});
  @override
  State<SonglistDetail> createState() => _SonglistDetailState();
}

class _SonglistDetailState extends State<SonglistDetail> {
  final _musicListKey = GlobalKey<SonglistDetailMusicListState>();

  /// 多选时取代底部迷你播放器的工具栏。
  final _toolbar = ValueNotifier<Widget?>(null);

  @override
  void dispose() {
    _toolbar.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    setComponentId(ComponentIds.songlistDetail, widget.componentId);
    requestLayoutFrame(() {
      _musicListKey.currentState?.loadList(widget.info['source'].toString(), widget.info['id'].toString());
    });
  }

  @override
  Widget build(BuildContext context) {
    // 与首页一样 edge-to-edge：不套底部 SafeArea，列表一直滚到屏幕底边、从迷你播放器与 home indicator
    // 下面透出来。套 SafeArea 时 iOS 底部 34pt 的指示条区是一条不滚动内容的背景色横条。
    return PageContent(
      bottomSafeArea: false,
      child: MuseloStatusBar(
        child: ListInfoScope(
          info: widget.info,
          child: Stack(children: [
            Positioned.fill(
              child: Builder(
                builder: (context) => ChromeInset(
                  bottom: floatingMiniPlayerInset(context),
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: SonglistDetailMusicList(key: _musicListKey, componentId: widget.componentId, toolbarHost: _toolbar),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<Widget?>(
                valueListenable: _toolbar,
                builder: (context, toolbar, _) => AnimatedSwitcher(
                  duration: MuseloMotion.of(context, MuseloMotion.standard),
                  layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomCenter, children: [...previous, ?current]),
                  child: toolbar == null
                      ? const FloatingMiniPlayer(key: ValueKey('player'), visibleName: ComponentIds.songlistDetail)
                      : Padding(
                          key: const ValueKey('toolbar'),
                          padding: EdgeInsetsDirectional.fromSTEB(HomeChromeMetrics.margin, 0, HomeChromeMetrics.margin, HomeChromeMetrics.bottomOf(context)),
                          child: GlassLayer(tintAmount: 0.62, child: toolbar),
                        ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
