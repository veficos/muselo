import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/badge.dart';
import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_alert.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../components/online_list/list_action.dart' show handlePlay;
import '../../../../../core/search/music_history.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'history_search.dart' show SearchSectionHeader;

/// 搜索页空白处的「搜索过的歌曲」：在搜索结果中播放过的歌曲，点按再次播放，× 移除，可整体清除。
///
/// 默认只显示前 8 首，其余可展开。数据来自 core/search/music_history.dart 的 searchMusicHistory。
class SearchMusicHistory extends StatefulWidget {
  const SearchMusicHistory({super.key});
  @override
  State<SearchMusicHistory> createState() => SearchMusicHistoryState();
}

class SearchMusicHistoryState extends State<SearchMusicHistory> {
  static const _collapsedCount = 8;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    loadSearchMusicHistory();
  }

  Future<void> _handleClear() async {
    final index = await showIosActionSheet(
      context: context,
      title: context.t('search_music_history'),
      actions: [
        IosAlertAction(context.t('search_history_clear'), destructive: true),
        IosAlertAction(context.t('cancel'), cancel: true),
      ],
    );
    if (index != 0 || !mounted) return;
    clearSearchMusicHistory();
  }

  // 再次播放后把这首歌重新记入历史（排到最前）。
  void _play(Map<String, dynamic> info) {
    handlePlay(info);
    addSearchMusicHistory(info);
  }

  Widget _row(BuildContext context, Map<String, dynamic> info) {
    final theme = context.theme;
    final name = info['name']?.toString() ?? '';
    final singer = info['singer']?.toString() ?? '';
    return MuseloButton(
      key: ValueKey(info['id']),
      height: scaleSizeH(52),
      padding: EdgeInsets.zero,
      onPress: () => _play(info),
      child: Row(children: [
        ExcludeSemantics(child: Icon(CupertinoIcons.music_note, size: scaleSizeW(18), color: theme.tokens.labelTertiary)),
        SizedBox(width: MuseloSpace.md),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            MuseloText(name, size: MuseloType.ptBody, color: theme.tokens.label, numberOfLines: 1),
            Row(children: [
              MuseloSourceBadge(info['source']?.toString(), type: 'tertiary'),
              if (singer.isNotEmpty) ...[
                SizedBox(width: MuseloSpace.xs),
                Flexible(child: MuseloText(singer, size: MuseloType.ptCaption, color: theme.tokens.labelSecondary, numberOfLines: 1)),
              ],
            ]),
          ]),
        ),
        Semantics(
          button: true,
          label: '${context.t('delete')} $name',
          excludeSemantics: true,
          child: MuseloTouchableOpacity(
            activeOpacity: 0.4,
            onPress: () => removeSearchMusicHistory(info['id']),
            child: SizedBox(
              width: MuseloSize.touchTarget,
              height: MuseloSize.touchTarget,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Icon(CupertinoIcons.xmark, size: scaleSizeW(14), color: theme.tokens.labelTertiary),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Map<String, dynamic>>>(
        valueListenable: searchMusicHistory,
        builder: (context, list, _) {
          if (list.isEmpty) return const SizedBox.shrink();
          final shown = _expanded || list.length <= _collapsedCount ? list : list.sublist(0, _collapsedCount);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SearchSectionHeader(
              title: context.t('search_music_history'),
              action: context.t('search_history_clear'),
              onAction: _handleClear,
            ),
            IosRowDivided(
              indent: scaleSizeW(18) + MuseloSpace.md,
              children: [for (final info in shown) _row(context, info)],
            ),
            if (shown.length < list.length)
              MuseloTouchableOpacity(
                activeOpacity: 0.4,
                onPress: () => setState(() => _expanded = true),
                child: Container(
                  height: MuseloSize.touchTarget,
                  alignment: AlignmentDirectional.centerStart,
                  child: MuseloText(
                    context.t('search_music_history_more', {'num': list.length}),
                    size: MuseloType.ptBody,
                    color: IosColors.tint(context.theme),
                  ),
                ),
              ),
          ]);
        },
      );
}
