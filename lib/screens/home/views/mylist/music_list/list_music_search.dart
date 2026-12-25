import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_theme.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/search_tip_list/index.dart';
import '../../../../../core/list.dart';
import '../../../../../event/app_event.dart';
import '../../../../../event/state_event.dart';
import '../../../../../models/types.dart';
import '../../../../../store/list/state.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/common.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'list_action.dart';
import '../../../../../utils/frame.dart';
import '../../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../../../theme/tokens/tokens.dart';

double get musicSearchItemHeight => scaleSizeH(46);
double get musicSearchItemStyleHeight => scaleSizeH(musicSearchItemHeight);

// 列表内搜索防抖 200ms；参数依次为 [关键词, 歌曲列表, 结果回调]。
final _debounceSearchList = debounce((args) {
  final cb = args![2] as void Function(List<MusicInfo>);
  cb(searchListMusic(args[1] as List<MusicInfo>, args[0] as String));
}, 200);

/// 列表内搜索的结果面板：显示匹配歌曲，点击后让列表滚动到该歌曲。
///
/// 当前列表切换或歌曲更新时按原关键词重新搜索。
class ListMusicSearch extends StatefulWidget {
  final void Function(MusicInfo info) onScrollToInfo;
  const ListMusicSearch({super.key, required this.onScrollToInfo});
  @override
  State<ListMusicSearch> createState() => ListMusicSearchState();
}

  // 异步结果以 [_currentListId] 校验，列表切换后到达的旧结果会被丢弃。
class ListMusicSearchState extends State<ListMusicSearch> {
  final _listKey = GlobalKey<SearchTipListState<MusicInfo>>();
  bool _visible = false;
  dynamic _currentListId = '';
  String _currentKeyword = '';

  void _handleShowList(String keyword, double height) {
    _listKey.currentState?.setHeight(height);
    _currentKeyword = keyword;
    final id = _currentListId = listState.activeListId;
    if (keyword.isNotEmpty) {
      getListMusics(id).then((list) {
        _debounceSearchList([
          keyword,
          list,
          (List<MusicInfo> result) {
            if (!legacyJsonEqual(_currentListId, id)) return;
            _listKey.currentState?.setList(result);
          },
        ]);
      });
    } else {
      _listKey.currentState?.setList([]);
    }
  }

  /// 按 [keyword] 搜索当前列表并展示结果；[height] 为结果面板高度。首次调用时先挂载结果列表再搜索。
  void search(String keyword, double height) {
    if (_listKey.currentState != null) {
      _handleShowList(keyword, height);
    } else {
      if (!_visible) setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_listKey, () => _handleShowList(keyword, height));
    }
  }

  void hide() {
    _currentKeyword = '';
    _currentListId = '';
    _listKey.currentState?.setList([]);
  }

  void _updateList(dynamic id) {
    _currentListId = id;
    if (_currentKeyword.isEmpty) return;
    getListMusics(listState.activeListId).then((list) {
      _debounceSearchList([
        _currentKeyword,
        list,
        (List<MusicInfo> result) {
          if (!legacyJsonEqual(_currentListId, id)) return;
          _listKey.currentState?.setList(result);
        },
      ]);
    });
  }

  void _handleChange(List<dynamic> ids) {
    if (!ids.contains(listState.activeListId)) return;
    _updateList(listState.activeListId);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('mylistToggled', _updateList);
    appEvent.on('myListMusicUpdate', _handleChange);
  }

  @override
  void dispose() {
    stateEvent.off('mylistToggled', _updateList);
    appEvent.off('myListMusicUpdate', _handleChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final theme = context.theme;
    return SearchTipList<MusicInfo>(
      key: _listKey,
      itemExtent: musicSearchItemStyleHeight,
      onPressBg: () => _listKey.currentState?.setList([]),
      renderItem: (context, item, index) => MuseloButton(
        height: musicSearchItemStyleHeight,
        padding: EdgeInsets.symmetric(horizontal: IosMetrics.rowInset),
        onPress: () => widget.onScrollToInfo(item),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  MuseloText(item.name, numberOfLines: 1, color: theme.tokens.label),
                  Padding(
                    padding: EdgeInsets.only(top: scaleSizeH(2)),
                    child: MuseloText(
                      [item.singer, item.meta['albumName']?.toString() ?? ''].where((s) => s.isNotEmpty).join(' · '),
                      numberOfLines: 1,
                      size: MuseloType.ptCaption,
                      color: theme.tokens.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            MuseloText(item.source, size: MuseloType.ptCaption, color: theme.tokens.labelTertiary),
          ],
        ),
      ),
    );
  }
}
