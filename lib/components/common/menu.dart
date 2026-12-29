/// 菜单项：[action] 是回调里用来区分点了哪一项的标识，[label] 是显示文字。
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
