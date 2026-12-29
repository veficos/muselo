import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../config/legacy_values.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/setting/hook.dart';
import 'history_search.dart';
import 'hot_search.dart';
import 'music_history.dart';
import '../../../../../core/search/music_history.dart' show searchMusicHistory, loadSearchMusicHistory;
import '../../../../../utils/frame.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../components/glass/chrome_inset.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 搜索页未输入关键词时的内容：最近搜索、搜索过的歌曲、热门搜索（前两项和最后一项受设置开关控制）；
/// 三者都没有时显示欢迎语。
class BlankView extends StatefulWidget {
  final void Function(dynamic keyword) onSearch;
  const BlankView({super.key, required this.onSearch});
  @override
  State<BlankView> createState() => BlankViewState();
}

class BlankViewState extends State<BlankView> with SettingWatcher<BlankView> {
  bool _visible = false;
  final _hotKey = GlobalKey<HotSearchState>();
  final _historyKey = GlobalKey<HistorySearchState>();

  @override
  List<String> get watchSettingKeys => const [
    'search.isShowHotSearch',
    'search.isShowHistorySearch',
  ];

  void _handleShow(dynamic source) {
    _hotKey.currentState?.show(legacyString(source));
    _historyKey.currentState?.show();
    loadSearchMusicHistory();
  }

  /// 显示空白页并加载平台 [source] 的热门搜索、搜索历史与搜索过的歌曲。首次调用时先挂载再加载。
  void show(dynamic source) {
    if (_visible) {
      _handleShow(source);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_hotKey, () => _handleShow(source));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    // 「搜索过的歌曲」不受两个开关控制：有记录就显示。
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: searchMusicHistory,
      builder: (context, songs, _) => _build(context, songs.isNotEmpty),
    );
  }

  Widget _build(BuildContext context, bool hasSongs) {
    final isShowHot = legacyTruthy(setting('search.isShowHotSearch'));
    final isShowHistory = legacyTruthy(setting('search.isShowHistorySearch'));
    if (isShowHot || isShowHistory || hasSongs) {
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            bottom: MuseloSpace.lg + ChromeInset.bottomOf(context),
            start: MuseloSpace.gutter,
            end: MuseloSpace.gutter,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isShowHistory)
                HistorySearch(key: _historyKey, onSearch: widget.onSearch),
              if (hasSongs) const SearchMusicHistory(),
              if (isShowHot) HotSearch(key: _hotKey, onSearch: widget.onSearch),
            ],
          ),
        ),
      );
    }
    final c = context.colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context) / 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ExcludeSemantics(child: Icon(CupertinoIcons.music_note_2, size: scaleSizeW(44), color: c.labelTertiary)),
          SizedBox(height: MuseloSpace.lg),
          MuseloText(
            context.t('search__welcome'),
            size: MuseloType.ptTitle3,
            fontWeight: MuseloType.medium,
            color: c.labelSecondary,
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }
}
