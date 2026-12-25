import '../../utils/legacy_undefined.dart';
import 'package:flutter/widgets.dart';

import '../../config/global_data.dart';
import '../../event/state_event.dart';
import '../../utils/hooks.dart';
import 'state.dart';

/// 全局字号缩放比例变化时重建。
class FontSizeBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, double fontSize) builder;
  const FontSizeBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<double>(event: stateEvent, eventName: 'fontSizeUpdated', getValue: () => commonState.fontSize, builder: builder);
}

/// 状态栏高度变化时重建。
class StatusbarHeightBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, double height) builder;
  const StatusbarHeightBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<double>(event: stateEvent, eventName: 'statusbarHeightUpdated', getValue: () => commonState.statusbarHeight, builder: builder);
}

/// 当前导航项变化时重建。
class NavActiveIdBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String id) builder;
  const NavActiveIdBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<String>(event: stateEvent, eventName: 'navActiveIdUpdated', getValue: () => commonState.navActiveId, builder: builder);
}

/// 背景图变化时重建。
class BgPicBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String? pic) builder;
  const BgPicBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<String?>(event: stateEvent, eventName: 'bgPicUpdated', getValue: () => commonState.bgPic, builder: builder);
}

/// 判断 [source] 当前是否可用（音质列表中有该平台，或是本地 / 网盘歌曲），在 apiSourceUpdated 时重新计算。
class AssertApiSupportBuilder extends StatelessWidget {
  final String source;
  final Widget Function(BuildContext context, bool supported) builder;
  const AssertApiSupportBuilder({super.key, required this.source, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<bool>(
      event: stateEvent,
      eventName: 'apiSourceUpdated',
      getValue: () => !legacyNullish(legacyProperty(muselo.qualityList, source)) || source == 'local' || source == 'cloud',
      builder: builder);
}

// 已登记的页面集合与 visibleNames 完全相同（数量相等且全部包含）才算可见。
bool _hasVisible(List<String> visibleNames, Map<String, String> ids) {
  final names = ids.keys.toList();
  return names.length == visibleNames.length ? visibleNames.every(names.contains) : false;
}

/// 监听页面可见性，返回取消监听的函数。
/// [visibleNames] 是该页面可见时路由栈中应存在的全部页面（ComponentIds 中的名称），
/// 与 commonState.componentIds 的键集合完全一致时视为可见；只在可见性变化时调用 [onChange]。
void Function() onPageVisible(List<String> visibleNames, void Function(bool visible) onChange) {
  var visible = _hasVisible(visibleNames, commonState.componentIds);
  void handleCheck(dynamic ids) {
    final res = _hasVisible(visibleNames, Map<String, String>.from(ids as Map));
    if (res == visible) return;
    visible = res;
    onChange(visible);
  }

  stateEvent.on('componentIdsUpdated', handleCheck);
  return () => stateEvent.off('componentIdsUpdated', handleCheck);
}

/// [onPageVisible] 的 State mixin 版本：在 initState 中调用 [listenPageVisible]，dispose 时自动取消监听。
mixin PageVisibleListener<T extends StatefulWidget> on State<T> {
  void Function()? _removePageVisible;
  void listenPageVisible(List<String> visibleNames, void Function(bool visible) onChange) {
    _removePageVisible?.call();
    _removePageVisible = onPageVisible(visibleNames, onChange);
  }

  @override
  void dispose() {
    _removePageVisible?.call();
    super.dispose();
  }
}
