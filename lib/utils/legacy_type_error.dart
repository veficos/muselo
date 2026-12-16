/// Preserve release Hermes error text at observable dynamic-value boundaries.
class LegacyTypeError extends ArgumentError {
  final String description;
  LegacyTypeError(this.description);

  @override
  String toString() => description;
}
