import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_alert.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/search/search.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/legacy_string.dart' show legacyString;
import '../../../../../utils/legacy_undefined.dart' show legacyNullish;
import '../../../../../utils/pixel_ratio.dart';

/// 把关键词转成显示文本：null / bool 为空串，列表逐项拼接；其他对象类型视为错误
/// （沿用原 React 渲染时的行为）。
String keywordDisplayText(dynamic value) {
  if (legacyNullish(value) || value is bool) return '';
  if (value is String || value is num) return legacyString(value);
  if (value is List) return value.map(keywordDisplayText).join();
  throw ArgumentError('Objects are not valid as a React child');
}

/// 分区标题行：大号标题 + 可选的行尾文字按钮（如 iOS 的「最近搜索 · 清除」）。
class SearchSectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SearchSectionHeader({super.key, required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(top: MuseloSpace.lg),
      child: SizedBox(
        height: MuseloSize.touchTarget,
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: MuseloText(title, size: MuseloType.ptTitle3, fontWeight: MuseloType.bold, color: theme.tokens.label, numberOfLines: 1),
            ),
          ),
          if (action != null)
            MuseloTouchableOpacity(
              activeOpacity: 0.4,
              onPress: onAction,
              child: Container(
                height: MuseloSize.touchTarget,
                padding: EdgeInsetsDirectional.only(start: MuseloSpace.md),
                alignment: AlignmentDirectional.centerEnd,
                child: MuseloText(action!, size: MuseloType.ptBody, color: IosColors.tint(theme)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// 一条最近搜索：点按搜索，长按或点行尾 × 删除（给了 [onRemove] 时）。
class KeywordItem extends StatelessWidget {
  final dynamic keyword;
  final void Function(dynamic) onSearch;
  final void Function(dynamic)? onRemove;
  const KeywordItem({super.key, required this.keyword, required this.onSearch, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final text = keywordDisplayText(keyword);
    return MuseloButton(
      height: scaleSizeH(46),
      padding: EdgeInsets.zero,
      onPress: () => onSearch(keyword),
      onLongPress: onRemove == null ? null : () => onRemove!(keyword),
      child: Row(children: [
        ExcludeSemantics(child: Icon(CupertinoIcons.clock, size: scaleSizeW(18), color: theme.tokens.labelTertiary)),
        SizedBox(width: MuseloSpace.md),
        Expanded(child: MuseloText(text, size: MuseloType.ptBody, color: theme.tokens.label, numberOfLines: 1)),
        if (onRemove != null)
          Semantics(
            button: true,
            label: '${context.t('delete')} $text',
            excludeSemantics: true,
            child: MuseloTouchableOpacity(
              activeOpacity: 0.4,
              onPress: () {
                onRemove!(keyword);
              },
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
}

/// 「最近搜索」分区：显示搜索历史，点按重新搜索，点 × 或长按删除单条，标题行可清空全部。
class HistorySearch extends StatefulWidget {
  final void Function(String keyword) onSearch;
  const HistorySearch({super.key, required this.onSearch});
  @override
  State<HistorySearch> createState() => HistorySearchState();
}

class HistorySearchState extends State<HistorySearch> {
  List<String> _list = [];

  /// 重新读取搜索历史并刷新。
  void show() {
    getSearchHistory().then((list) {
      if (mounted) setState(() => _list = list);
    });
  }

  /// 清空不可撤销：先用 Action Sheet 确认（破坏性按钮为红色）。
  Future<void> _handleClear() async {
    final index = await showIosActionSheet(
      context: context,
      title: context.t('search_history_search'),
      actions: [
        IosAlertAction(context.t('search_history_clear'), destructive: true),
        IosAlertAction(context.t('cancel'), cancel: true),
      ],
    );
    if (index != 0 || !mounted) return;
    clearHistoryList();
    setState(() => _list = []);
  }

  // 历史按下标删除，所以先在本地副本里定位。
  void _handleRemove(String keyword) {
    final list = [..._list];
    final index = list.indexOf(keyword);
    if (index < 0) return;
    list.removeAt(index);
    removeHistoryWord(index);
    setState(() => _list = list);
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SearchSectionHeader(
        title: context.t('search_history_search'),
        action: context.t('search_history_clear'),
        onAction: _handleClear,
      ),
      IosRowDivided(
        indent: scaleSizeW(18) + MuseloSpace.md,
        children: [
          for (final k in _list)
            KeywordItem(key: ValueKey(k), keyword: k, onSearch: (word) => widget.onSearch(word), onRemove: (word) => _handleRemove(word)),
        ],
      ),
    ]);
  }
}
