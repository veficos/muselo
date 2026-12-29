import '../../../../utils/legacy_undefined.dart' show legacyNullish;
import '../../../../utils/legacy_string.dart' show legacyString;
import '../../../../config/legacy_values.dart' show legacyTruthy;
import 'package:flutter/scheduler.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../theme/theme.dart';
import '../../../../theme/tokens/tokens.dart';

import '../../../../components/common/button.dart';
import '../../../../components/common/text.dart';
import '../../../../components/search_tip_list/index.dart';
import '../../../../core/search/search.dart';
import '../../../../utils/common.dart';
import '../../../../utils/music_sdk/index.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../../../utils/frame.dart';

// 与 history_search.dart 的 keywordDisplayText 相同：把联想项转成显示文本。
String _displayTipText(dynamic value) {
  if (legacyNullish(value) || value is bool) return '';
  if (value is String || value is num) return legacyString(value);
  if (value is List) return value.map(_displayTipText).join();
  throw ArgumentError('Objects are not valid as a React child');
}

double get itemHeight => scaleSizeH(MuseloSize.ptTouchTarget);
double get itemStyleHeight => itemHeight;

final _debounceTipSearch = debounce((args) {
  final keyword = args![0] as String;
  final source = args[1] as String;
  final callback = args[2] as void Function(List<dynamic>);
  musicSdk[source]?.tipSearch
      ?.search(keyword)
      .then(callback)
      .catchError((_) {});
}, 200);

/// 防抖 200ms 后向平台 [source] 请求 [keyword] 的联想词，失败时静默忽略。
void debounceTipSearch(
  String keyword,
  String source,
  void Function(List<dynamic>) callback,
) => _debounceTipSearch([keyword, source, callback]);

/// 搜索框下方的联想词列表，点击联想词直接搜索。
class TipList extends StatefulWidget {
  final void Function(dynamic keyword) onSearch;
  const TipList({super.key, required this.onSearch});
  @override
  State<TipList> createState() => TipListState();
}

class TipListState extends State<TipList> {
  final _listKey = GlobalKey<SearchTipListState<dynamic>>();
  bool _visible = false;
  bool _visibleList = false;

  // 只采用与当前输入一致的联想结果；联想列表不可见时只更新状态不显示。
  void _handleSearch(dynamic keyword, double height) {
    _listKey.currentState?.setHeight(height);
    setSearchText(keyword);
    if (legacyTruthy(keyword)) {
      setTipListInfo(keyword, searchState.tempSource);
      debounceTipSearch(keyword, searchState.tempSource, (list) {
        if (keyword != searchState.tipListInfo.text) return;
        setTipList(list);
        if (!_visibleList || !mounted) return;
        _listKey.currentState?.setList(list);
      });
    } else {
      setTipListInfo(keyword, searchState.tempSource);
      setTipList([]);
      _listKey.currentState?.setList([]);
    }
  }

  void _handleShowList(double height) {
    _listKey.currentState?.setHeight(height);
    if (searchState.tipListInfo.list.isNotEmpty) {
      _visibleList = true;
      _listKey.currentState?.setList([...searchState.tipListInfo.list]);
    }
  }

  // 联想列表懒挂载：首次使用时先挂载再执行 [fn]；本帧还能完成挂载时等到帧末，否则直接执行。
  void _ensureVisible(VoidCallback fn) {
    if (_listKey.currentState != null) {
      fn();
    } else {
      if (!_visible) setState(() => _visible = true);
      requestAnimationFrame(() {
        final binding = SchedulerBinding.instance;
        final phase = binding.schedulerPhase;
        final frameCanStillMount = binding.hasScheduledFrame ||
            phase == SchedulerPhase.transientCallbacks ||
            phase == SchedulerPhase.midFrameMicrotasks ||
            phase == SchedulerPhase.persistentCallbacks;
        if (!mounted ||
            _listKey.currentState != null ||
            !_visible ||
            !frameCanStillMount) {
          fn();
        } else {
          SchedulerBinding.instance.endOfFrame.then((_) => fn());
        }
      });
    }
  }

  /// 记录正在输入的关键词并（防抖后）拉取联想词。
  void search(dynamic keyword, double height) =>
      _ensureVisible(() => _handleSearch(keyword, height));

  /// 显示上次的联想结果（如果有）。
  void show(double height) {
    _visibleList = true;
    _ensureVisible(() => _handleShowList(height));
  }

  /// 隐藏联想列表（下一帧执行）。
  void hide() {
    requestAnimationFrame(() {
      _visibleList = false;
      _listKey.currentState?.setList([]);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return SearchTipList<dynamic>(
      key: _listKey,
      itemExtent: itemStyleHeight,
      onPressBg: () => _listKey.currentState?.setList([]),
      renderItem: (context, item, index) => MuseloButton(
        height: itemStyleHeight,
        padding: EdgeInsets.symmetric(horizontal: MuseloSpace.gutter),
        alignment: AlignmentDirectional.centerStart,
        onPress: () => widget.onSearch(item),
        child: Row(children: [
          ExcludeSemantics(child: Icon(CupertinoIcons.search, size: scaleSizeW(16), color: context.theme.tokens.labelTertiary)),
          SizedBox(width: MuseloSpace.md),
          Expanded(child: MuseloText(_displayTipText(item), size: MuseloType.ptCallout, color: context.theme.tokens.label, numberOfLines: 1)),
        ]),
      ),
    );
  }
}
