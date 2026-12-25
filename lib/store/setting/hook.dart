import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../config/legacy_values.dart';
import 'state.dart';

/// 监听单个设置项，值变化时重建。[T] 为 bool 时按真值语义转换原始值。
class SettingValueBuilder<T> extends StatefulWidget {
  final String settingKey;
  final Widget Function(BuildContext context, T value) builder;
  const SettingValueBuilder({
    super.key,
    required this.settingKey,
    required this.builder,
  });
  @override
  State<SettingValueBuilder<T>> createState() => _SettingValueBuilderState<T>();
}

class _SettingValueBuilderState<T> extends State<SettingValueBuilder<T>> {
  late T value;
  T _readValue() {
    final raw = settingState.setting[widget.settingKey];
    return (T == bool ? legacyTruthy(raw) : raw) as T;
  }

  void _handle(List<String> keys, Map<String, dynamic> _) {
    if (!keys.contains(widget.settingKey)) return;
    if (!mounted) return;
    setState(() => value = _readValue());
  }

  @override
  void initState() {
    super.initState();
    value = _readValue();
    stateEvent.on('configUpdated', _handle);
  }

  @override
  void didUpdateWidget(covariant SettingValueBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settingKey != widget.settingKey) value = _readValue();
  }

  @override
  void dispose() {
    stateEvent.off('configUpdated', _handle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, value);
}

/// 任意设置变化时以整个设置表重建。
class SettingBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, Map<String, dynamic> setting)
  builder;
  const SettingBuilder({super.key, required this.builder});
  @override
  State<SettingBuilder> createState() => _SettingBuilderState();
}

class _SettingBuilderState extends State<SettingBuilder> {
  void _handle(List<String> keys, Map<String, dynamic> _) {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('configUpdated', _handle);
  }

  @override
  void dispose() {
    stateEvent.off('configUpdated', _handle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, settingState.setting);
}

/// State mixin：[watchSettingKeys] 中任一设置变化时重建，并提供 [setting] 读取当前值。
mixin SettingWatcher<T extends StatefulWidget> on State<T> {
  List<String> get watchSettingKeys;
  void _handleSettingUpdate(List<String> keys, Map<String, dynamic> _) {
    if (!mounted) return;
    if (keys.any(watchSettingKeys.contains)) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('configUpdated', _handleSettingUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('configUpdated', _handleSettingUpdate);
    super.dispose();
  }

  dynamic setting(String key) => settingState.setting[key];
}
