import 'package:flutter/widgets.dart';

import '../config/constant.dart';
import '../store/setting/hook.dart' show SettingValueBuilder;
import '../store/setting/state.dart' show settingState;
import 'common.dart' show updateSetting;
import 'list.dart' show moveUserList;

// 收藏页（手机）与侧边栏、收藏页（PC）里「我的列表」的显示方式：
// - 「播放列表」「我的收藏」两个系统列表可以隐藏、恢复显示；
// - 它们也能和自建列表一起拖动排序。
//
// 列表数据（allList）的顺序不变，系统列表始终在最前，菜单下标等仍按它计算；这里只决定显示顺序：
// 自建列表的先后保存在列表数据里（moveUserList），系统列表在显示顺序中的位置保存在设置里。

/// 设置项：被隐藏的系统列表 id，逗号分隔（设置只保存基本类型）。
const hiddenSystemListsSetting = 'list.hiddenSystemLists';

/// 设置项：[defaultList, love] 在显示顺序（含隐藏项）中的下标，逗号分隔。
const systemListPositionsSetting = 'list.systemListPositions';

/// 可以隐藏、参与排序的系统列表，按默认显示顺序排列。
const layoutSystemListIds = [ListIds.defaultList, ListIds.love];

bool _isLayoutSystem(dynamic id) => layoutSystemListIds.contains(id);

List<String> _hiddenOf(dynamic value) => [
      for (final v in (value?.toString() ?? '').split(','))
        if (_isLayoutSystem(v.trim())) v.trim(),
    ];

List<int> _positionsOf(dynamic value) {
  final parts = (value?.toString() ?? '').split(',');
  return [
    for (var i = 0; i < layoutSystemListIds.length; i++)
      (i < parts.length ? int.tryParse(parts[i].trim()) : null) ?? i,
  ];
}

/// 当前被隐藏的系统列表 id。
List<String> get hiddenSystemLists => _hiddenOf(settingState.setting[hiddenSystemListsSetting]);

/// 按显示顺序排列的全部列表（含隐藏项）：自建列表按数据顺序，系统列表插到保存的位置上。
List<Map<String, dynamic>> orderedMyLists(List<Map<String, dynamic>> allLists, [dynamic positions]) {
  final pos = _positionsOf(positions ?? settingState.setting[systemListPositionsSetting]);
  final result = [for (final l in allLists) if (!_isLayoutSystem(l['id'])) l];
  final system = <(int, Map<String, dynamic>)>[
    for (var i = 0; i < layoutSystemListIds.length; i++)
      for (final l in allLists)
        if (l['id'] == layoutSystemListIds[i]) (pos[i], l),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  // 从小到大插入，前面插入的不会挪动后面的目标位置；超出范围的放到末尾。
  for (final (p, l) in system) {
    result.insert(p.clamp(0, result.length), l);
  }
  return result;
}

/// 显示用的列表：[orderedMyLists] 去掉被隐藏的系统列表。
List<Map<String, dynamic>> visibleMyLists(List<Map<String, dynamic>> allLists, {dynamic hidden, dynamic positions}) {
  final h = _hiddenOf(hidden ?? settingState.setting[hiddenSystemListsSetting]);
  return [for (final l in orderedMyLists(allLists, positions)) if (!h.contains(l['id'])) l];
}

/// 拖动排序：把 [id] 移到可见列表（[visibleMyLists] 的顺序）的第 [index] 位。
///
/// 隐藏的系统列表保持原来在完整顺序中的位置；自建列表的新先后写回列表数据，系统列表的位置写入设置。
Future<void> reorderMyList(List<Map<String, dynamic>> allLists, String id, int index) async {
  final full = [for (final l in orderedMyLists(allLists)) l['id'].toString()];
  final hidden = hiddenSystemLists;
  final visible = [for (final i in full) if (!hidden.contains(i)) i];
  if (!visible.remove(id)) return;
  visible.insert(index.clamp(0, visible.length), id);
  // 隐藏项按原下标放回，其余位置依次填入新的可见顺序。
  final hiddenAt = {for (var i = 0; i < full.length; i++) if (hidden.contains(full[i])) i: full[i]};
  final next = <String>[];
  var v = 0;
  for (var i = 0; i < full.length; i++) {
    next.add(hiddenAt[i] ?? visible[v++]);
  }
  updateSetting({systemListPositionsSetting: [for (final s in layoutSystemListIds) next.indexOf(s)].join(',')});
  if (!_isLayoutSystem(id)) {
    final user = [for (final i in next) if (!_isLayoutSystem(i)) i];
    final before = [for (final i in full) if (!_isLayoutSystem(i)) i];
    final to = user.indexOf(id);
    if (to != before.indexOf(id)) await moveUserList(id, to);
  }
}

/// 隐藏或恢复显示一个系统列表。
void setSystemListHidden(String id, bool hide) {
  if (!_isLayoutSystem(id)) return;
  final hidden = [...hiddenSystemLists]..remove(id);
  if (hide) hidden.add(id);
  updateSetting({hiddenSystemListsSetting: hidden.join(',')});
}

/// 隐藏项或系统列表位置变化时重建：builder 收到（隐藏的 id, 位置设置原值）。
class MyListLayoutBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, List<String> hidden, dynamic positions) builder;
  const MyListLayoutBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => SettingValueBuilder<dynamic>(
        settingKey: hiddenSystemListsSetting,
        builder: (context, hidden) => SettingValueBuilder<dynamic>(
          settingKey: systemListPositionsSetting,
          builder: (context, positions) => builder(context, _hiddenOf(hidden), positions),
        ),
      );
}
