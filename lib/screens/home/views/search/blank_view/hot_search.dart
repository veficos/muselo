import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../core/hot_search.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'history_search.dart' show SearchSectionHeader, keywordDisplayText;

/// 最多显示的热门词数（两列各 10 条）。
const _maxHot = 20;

/// 「热门搜索」分区：两列排行。
class HotSearch extends StatefulWidget {
  final void Function(dynamic keyword) onSearch;
  const HotSearch({super.key, required this.onSearch});
  @override
  State<HotSearch> createState() => HotSearchState();
}

class HotSearchState extends State<HotSearch> {
  List<dynamic> _list = [];

  /// 拉取平台 [source] 的热门搜索；失败时保持原样不提示。
  void show(String source) {
    getList(source).then((list) {
      if (mounted) setState(() => _list = list);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    final list = _list.take(_maxHot).toList();
    final half = (list.length / 2).ceil();
    Widget column(int start, int end) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = start; i < end; i++)
            _HotItem(key: ValueKey(i), rank: i + 1, keyword: list[i], onSearch: widget.onSearch),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SearchSectionHeader(title: context.t('search_hot_search')),
      SizedBox(height: MuseloSpace.xs),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: column(0, half)),
        SizedBox(width: MuseloSpace.md),
        Expanded(child: column(half, list.length)),
      ]),
    ]);
  }
}

// 一条热门词：排名（前三名强调色加粗）+ 关键词。
class _HotItem extends StatelessWidget {
  final int rank;
  final dynamic keyword;
  final void Function(dynamic keyword) onSearch;
  const _HotItem({super.key, required this.rank, required this.keyword, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final top = rank <= 3;
    return MuseloButton(
      height: scaleSizeH(40),
      padding: EdgeInsets.zero,
      onPress: () => onSearch(keyword),
      child: Row(children: [
        SizedBox(
          width: scaleSizeW(24),
          child: ExcludeSemantics(
            child: MuseloText(
              '$rank',
              size: MuseloType.ptCallout,
              fontWeight: top ? MuseloType.bold : MuseloType.medium,
              color: top ? theme.tokens.accent : theme.tokens.labelTertiary,
            ),
          ),
        ),
        Expanded(
          child: MuseloText(
            keywordDisplayText(keyword),
            size: MuseloType.ptCallout,
            color: theme.tokens.label,
            fontWeight: top ? MuseloType.medium : null,
            numberOfLines: 1,
          ),
        ),
      ]),
    );
  }
}
