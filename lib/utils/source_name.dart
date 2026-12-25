import '../lang/i18n.dart';

/// 来源 id（kw / kg / tx / wy / mg / bi / ty 等）→ 徽标上显示的本地化短名。
///
/// 集中在这里的原因：歌曲行、播放队列、桌面表格等多处都显示来源徽标，直接 `toUpperCase()` 得到的
/// TY / BI / MG 是内部代号，普通用户看不懂；统一用 `source_short_<id>` 文案，各处显示一致，新增来源只需补语言键。
/// 平台脚本可能带来未知 id，查不到文案时退回大写 id，保证不显示空白。
String sourceShortName(String? source) {
  final id = (source ?? '').trim().toLowerCase();
  if (id.isEmpty) return '';
  final name = i18n.t('source_short_$id');
  return name.isNotEmpty ? name : id.toUpperCase();
}
