import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/popup.dart';
import '../../../../../../components/ios/ios_states.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../plugins/sync/data.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../utils/frame.dart';
import '../../../../../../config/legacy_values.dart';
import '../../../../../../utils/legacy_undefined.dart';
import '../../../../../../theme/tokens/tokens.dart';

// 把历史条目转成显示文本（沿用原 React 渲染规则：对象类型视为错误）。
String _historyText(dynamic value) {
  if (legacyNullish(value) || value is bool) return '';
  if (value is String) return value;
  if (value is num) return legacyNumberString(value);
  if (value is List) return value.map(_historyText).join();
  throw ArgumentError('Objects are not valid as a React child');
}

// 一条历史地址：点按选用，行尾 × 删除。
class _HistoryListItem extends StatelessWidget {
  final dynamic item;
  final int index;
  final void Function(int index) onRemove;
  final void Function(int index) onSelect;
  const _HistoryListItem({
    required this.item,
    required this.index,
    required this.onRemove,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosRow(
      title: _historyText(item),
      onTap: () => onSelect(index),
      trailing: Semantics(
        button: true,
        label: context.t('delete'),
        excludeSemantics: true,
        child: MuseloTouchableOpacity(
          onPress: () => onRemove(index),
          child: SizedBox.square(
            dimension: IosMetrics.touchTarget,
            child: Center(child: Icon(CupertinoIcons.xmark_circle_fill, size: scaleSizeW(20), color: IosColors.tertiaryLabel(theme))),
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends StatefulWidget {
  final void Function(dynamic item) onSelect;
  const _HistoryList({super.key, required this.onSelect});
  @override
  State<_HistoryList> createState() => _HistoryListState();
}

// 历史地址弹出层：懒挂载，首次 show 时才创建。
class _HistoryListState extends State<_HistoryList> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  bool _visible = false;
  List<dynamic> _list = [];

  // 弹出后下一帧读取历史地址。
  void _handleShow() {
    _popupKey.currentState?.setVisible(true);
    requestAnimationFrame(() {
      getSyncHostHistory().then((historyList) {
        if (!mounted) return;
        final items = historyList is String
            ? historyList.runes.map(String.fromCharCode).toList()
            : historyList is List
            ? List<dynamic>.of(historyList)
            : throw ArgumentError("History is not iterable");
        setState(() => _list = items);
      }).ignore();
    });
  }

  void show() {
    if (_visible) {
      _handleShow();
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_popupKey, () => _handleShow());
    }
  }

  void _handleSelect(int index) {
    _popupKey.currentState?.setVisible(false);
    widget.onSelect(_list[index]);
  }

  // 删除时先写入存储再更新本地列表，两者都按下标。
  void _handleRemove(int index) {
    removeSyncHostHistory(index).ignore();
    setState(() {
      final newList = [..._list];
      newList.removeAt(index);
      _list = newList;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return MuseloPopup(
      key: _popupKey,
      title: context.t('setting_sync_history_title'),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: MuseloSpace.sm),
        child: _list.isNotEmpty
            ? IosSection(
                children: [
                  for (var i = 0; i < _list.length; i++)
                    _HistoryListItem(
                      item: _list[i],
                      index: i,
                      onRemove: _handleRemove,
                      onSelect: _handleSelect,
                    ),
                ],
              )
            : IosEmptyState(
                icon: CupertinoIcons.clock,
                title: context.t('setting_sync_history_empty'),
                inline: true,
              ),
      ),
    );
  }
}

/// 「同步历史地址」入口：已启用同步时禁用，点按弹出历史地址列表。
class History extends StatefulWidget {
  final void Function(dynamic host) setHost;
  const History({super.key, required this.setHost});
  @override
  State<History> createState() => _HistoryState();
}

  // 选中历史地址后同时更新界面与保存的同步地址。
class _HistoryState extends State<History> {
  final _listKey = GlobalKey<_HistoryListState>();

  void _showPopup() => _listKey.currentState?.show();

  void _handleSelect(dynamic item) {
    widget.setHost(item);
    setSyncHost(item).ignore();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingValueBuilder<bool>(
          settingKey: 'sync.enable',
          builder: (context, isEnableSync) => IosRow(
            title: context.t('setting_sync_history'),
            chevron: true,
            disabled: isEnableSync,
            onTap: _showPopup,
          ),
        ),
        _HistoryList(key: _listKey, onSelect: _handleSelect),
      ],
    );
  }
}
