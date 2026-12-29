import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../components/ios/ios_list.dart' show IosTileColor;
import '../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../lang/i18n.dart';
import '../../../../store/setting/hook.dart';
import '../../../../core/theme_engine/registry.dart' show findThemeScript;
import '../../../../utils/platform_features.dart';
import 'main.dart';
import 'settings/player/play_high_quality.dart' show playQualityShortLabel;

/// 设置首页的一个入口（对应一个设置二级页）。
class SettingEntry {
  final SettingScreenIds id;
  final IconData icon;

  /// 图标色块的 iOS 系统色（参照 iOS「设置」，每个入口一种颜色）。
  final IosTileColor color;

  /// 摘要依赖的配置键；为 null 时没有摘要。[summary] 把该配置值转成显示文字。
  final String? summaryKey;
  final String Function(BuildContext context, dynamic value)? summary;

  /// 标题的语言键；缺省为 `setting_<id>`（合并后的页面用组名作标题，如「搜索与列表」）。
  final String? titleKey;

  const SettingEntry(this.id, this.icon, this.color, {this.summaryKey, this.summary, this.titleKey});

  String title(BuildContext context) => context.t(titleKey ?? 'setting_$id');
}

/// 设置首页的一个分组。
class SettingGroup {
  final String titleKey;
  final List<SettingEntry> allEntries;
  const SettingGroup(this.titleKey, this.allEntries);

  /// 当前平台可用的入口（如 iOS 不显示桌面歌词）。
  List<SettingEntry> get entries => [for (final e in allEntries) if (settingScreenAvailable(e.id)) e];
}

/// 设置二级页在当前平台是否可用（桌面歌词只在支持的平台显示）。
bool settingScreenAvailable(String id) => id != 'lyric_desktop' || supportsDesktopLyric;

/// 当前平台可用的设置页，顺序同 SETTING_SCREENS（横屏左侧导航用）。
List<String> get availableSettingScreens => [for (final id in SETTING_SCREENS) if (settingScreenAvailable(id)) id];

String _onOff(BuildContext context, dynamic v) => context.t(legacyTruthy(v) ? 'setting_summary_on' : 'setting_summary_off');

String _themeName(BuildContext context, dynamic id) {
  return findThemeScript(id?.toString())?.name ?? '';
}

String _langName(BuildContext context, dynamic id) {
  for (final l in langList) {
    if (l.locale == id) return l.name;
  }
  return '';
}

/// 设置首页的分组与入口。每个入口一种固定的 iOS 系统色（不随主题变化，便于按颜色快速辨认）。
final settingGroups = <SettingGroup>[
  SettingGroup('setting_group_personalize', [
    SettingEntry('appearance', CupertinoIcons.paintbrush_fill, IosTileColor.blue, summaryKey: 'theme.id', summary: _themeName),
    SettingEntry('basic', CupertinoIcons.gear_alt_fill, IosTileColor.gray, summaryKey: 'common.langId', summary: _langName),
    const SettingEntry('list', CupertinoIcons.list_bullet, IosTileColor.orange, titleKey: 'setting_group_content'),
  ]),
  SettingGroup('setting_group_playback', [
    const SettingEntry('sources', CupertinoIcons.square_stack_3d_up_fill, IosTileColor.teal),
    SettingEntry('player', CupertinoIcons.music_note_2, IosTileColor.pink, summaryKey: 'player.playQuality', summary: (c, v) => playQualityShortLabel(c, v?.toString())),
    const SettingEntry('lyric_desktop', CupertinoIcons.text_quote, IosTileColor.purple, summaryKey: 'desktopLyric.enable', summary: _onOff),
  ]),
  const SettingGroup('setting_group_data', [
    SettingEntry('local', CupertinoIcons.music_note_list, IosTileColor.red),
    SettingEntry('services', CupertinoIcons.cloud_fill, IosTileColor.cyan),
    SettingEntry('other', CupertinoIcons.archivebox_fill, IosTileColor.gray),
  ]),
  const SettingGroup('setting_group_about', [
    SettingEntry('version', CupertinoIcons.arrow_down_circle_fill, IosTileColor.green),
    SettingEntry('about', CupertinoIcons.info_circle_fill, IosTileColor.blue),
  ]),
];

/// 按 id 查找当前平台可用的入口。
SettingEntry? settingEntryOf(SettingScreenIds id) {
  for (final g in settingGroups) {
    for (final e in g.entries) {
      if (e.id == id) return e;
    }
  }
  return null;
}

/// 入口行右侧的当前值摘要；随对应配置项变化刷新，没有摘要的入口给出空串。
class SettingEntrySummaryBuilder extends StatelessWidget {
  final SettingEntry entry;
  final Widget Function(BuildContext context, String summary) builder;
  const SettingEntrySummaryBuilder({super.key, required this.entry, required this.builder});

  @override
  Widget build(BuildContext context) {
    final key = entry.summaryKey;
    if (key == null) return builder(context, '');
    return SettingValueBuilder<dynamic>(
      settingKey: key,
      builder: (context, value) => builder(context, entry.summary?.call(context, value) ?? ''),
    );
  }
}
