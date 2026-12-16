import 'dart:async';

import 'package:flutter/material.dart';

import '../../lang/i18n.dart';
import '../ios/ios_alert.dart';
import '../ios/ios_theme.dart';

import '../../utils/view_measurement.dart';

class MuseloMenuItem {
  final String action;
  final String label;
  final bool disabled;
  const MuseloMenuItem(this.action, this.label, {this.disabled = false});
  MuseloMenuItem copyWith({bool? disabled, String? label}) => MuseloMenuItem(
    action,
    label ?? this.label,
    disabled: disabled ?? this.disabled,
  );
}

/// 对应 Position { w, h, x, y }
class MenuPosition {
  final double x;
  final double y;
  final double w;
  final double h;
  const MenuPosition({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });
  factory MenuPosition.fromMeasurement(ViewMeasurement result) {
    double ceil(double? value) => (value ?? double.nan).ceilToDouble();
    return MenuPosition(
      x: ceil(result.pageX),
      y: ceil(result.pageY),
      w: ceil(result.width),
      h: ceil(result.height),
    );
  }
}

/// 需要用红色强调的 action（删除、清空等）。
const _destructiveActions = {'remove', 'delete', 'clear', 'clearList', 'removeList'};

class MuseloMenu extends StatefulWidget {
  final List<MuseloMenuItem> menus;
  final void Function(MuseloMenuItem menu) onPress;
  final VoidCallback? onHide;

  const MuseloMenu({super.key, required this.menus, required this.onPress, this.onHide});

  @override
  State<MuseloMenu> createState() => MuseloMenuState();
}

class MuseloMenuState extends State<MuseloMenu> {
  bool _showing = false;

  /// [position] 仅为兼容调用方保留、不再使用：操作列表总是从底部升起。
  void show([MenuPosition? position]) {
    if (_showing || !mounted) return;
    _showing = true;
    IosHaptics.medium();
    unawaited(_present());
  }

  Future<void> _present() async {
    final items = widget.menus;
    final index = await showIosActionSheet(
      context: context,
      actions: [
        for (final m in items)
          IosAlertAction(
            m.label,
            disabled: m.disabled,
            destructive: _destructiveActions.contains(m.action),
          ),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    _showing = false;
    if (!mounted) return;
    widget.onHide?.call();
    if (index == null || index >= items.length) return;
    widget.onPress(items[index]);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
