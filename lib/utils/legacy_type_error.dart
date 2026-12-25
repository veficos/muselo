/// 在外部可观察到的动态值边界上，保留原版 release Hermes 引擎的 TypeError 文案；toString 只输出该文案。
class LegacyTypeError extends ArgumentError {
  final String description;
  LegacyTypeError(this.description);

  @override
  String toString() => description;
}
