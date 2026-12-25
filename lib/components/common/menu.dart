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
