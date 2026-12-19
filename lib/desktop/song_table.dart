import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../components/common/badge.dart';
import '../components/common/song_artwork.dart';
import '../components/common/text.dart';
import '../components/player/player_bar/components/event_arg_builder.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import '../event/state_event.dart';
import '../lang/i18n.dart';
import '../models/types.dart';
import '../store/player/state.dart';
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import '../components/ios/ios_pull_down_menu.dart';
import '../core/common.dart' show updateSetting;
import '../store/setting/hook.dart' show SettingValueBuilder;
import '../store/setting/state.dart' show settingState;
import 'shell/controls.dart';
import 'song_row.dart';
import '../components/common/singer_link.dart';

/// 桌面歌曲表格的行高。比手机的 60pt 列表行紧凑，仍留出 30pt 封面。
const double desktopTrackRowHeight = 44;

/// 表头高度。
const double desktopTrackHeaderHeight = 30;

/// 表格左右留白，与页面标题对齐。
const double desktopTableInset = 20;

/// 表格的列。标题总是显示；歌手、专辑、文件名由用户在表头选择，时长跟随「显示时长」设置。
enum DesktopTrackField { title, artist, album, time, fileName }

/// 用户选择显示的可选列存在这个设置里（逗号分隔）。
const desktopTrackColumnsKey = 'desktop.trackColumns';

const _optionalFields = [DesktopTrackField.artist, DesktopTrackField.album, DesktopTrackField.fileName];

Set<DesktopTrackField> _chosenFields() {
  final raw = settingState.setting[desktopTrackColumnsKey];
  final names = (raw is String ? raw : 'artist,album').split(',').map((e) => e.trim()).toSet();
  return {for (final f in _optionalFields) if (names.contains(f.name)) f};
}

String _fieldLabel(DesktopTrackField f) => switch (f) {
      DesktopTrackField.title => i18n.t('desktop_col_title'),
      DesktopTrackField.artist => i18n.t('desktop_col_artist'),
      DesktopTrackField.album => i18n.t('desktop_col_album'),
      DesktopTrackField.time => i18n.t('desktop_col_time'),
      DesktopTrackField.fileName => i18n.t('desktop_col_file_name'),
    };

/// 显示哪些列：用户选中的列，再按内容区宽度从低优先级（文件名 → 专辑 → 歌手）往高收起；
/// 歌手列收起时歌手名移到歌名下面。
class DesktopTrackColumns {
  final bool artist;
  final bool album;
  final bool time;
  final bool fileName;
  const DesktopTrackColumns({required this.artist, required this.album, required this.time, this.fileName = false});

  /// [time] 为调用方是否允许时长列（例如部分在线列表没有时长）；还要「显示时长」设置开着。
  factory DesktopTrackColumns.of(double width, {bool time = true}) {
    final chosen = _chosenFields();
    final showTime = time && legacyTruthy(settingState.setting['list.isShowInterval']);
    // 序号 44 + 「⋯」40 + 标题至少约 300（含封面）+ 时长 64；每多一列约 156（含间距）。
    var room = width - 44 - 40 - 300 - (showTime ? 64 : 0) + 140;
    bool take(DesktopTrackField f) {
      if (!chosen.contains(f) || room < 156) return false;
      room -= 156;
      return true;
    }
    final artist = take(DesktopTrackField.artist);
    final album = take(DesktopTrackField.album);
    final fileName = take(DesktopTrackField.fileName);
    return DesktopTrackColumns(artist: artist, album: album, time: showTime, fileName: fileName);
  }
}

/// 表格的排序：只改变显示顺序，不改动歌单本身。
class DesktopTrackSort {
  final DesktopTrackField field;
  final bool descending;
  const DesktopTrackSort(this.field, {this.descending = false});

  /// 点表头：未排序 → 升序 → 降序 → 恢复原顺序。
  static DesktopTrackSort? next(DesktopTrackSort? current, DesktopTrackField field) {
    if (current == null || current.field != field) return DesktopTrackSort(field);
    if (!current.descending) return DesktopTrackSort(field, descending: true);
    return null;
  }

  @override
  bool operator ==(Object other) => other is DesktopTrackSort && other.field == field && other.descending == descending;
  @override
  int get hashCode => Object.hash(field, descending);
}

/// 歌曲的文件名：本地歌曲取文件路径的最后一段，网盘歌曲取网盘里的文件名；在线歌曲没有文件名。
String desktopTrackFileName(Map item) {
  final meta = item['meta'] is Map ? item['meta'] as Map : const {};
  final path = meta['filePath'];
  if (path is String && path.isNotEmpty) return path.split(RegExp(r'[\\/]')).last;
  final cloud = meta['cloud'];
  if (cloud is Map && cloud['name'] is String) return cloud['name'] as String;
  return '';
}

int _seconds(dynamic interval) {
  if (interval is! String || interval.isEmpty) return -1;
  var total = 0;
  for (final part in interval.split(':')) {
    total = total * 60 + (int.tryParse(part.trim()) ?? 0);
  }
  return total;
}

String _sortText(Map item, DesktopTrackField f) => switch (f) {
      DesktopTrackField.title => item['name']?.toString() ?? '',
      DesktopTrackField.artist => item['singer']?.toString() ?? '',
      DesktopTrackField.album => (item['meta'] is Map ? (item['meta'] as Map)['albumName']?.toString() : null) ?? '',
      DesktopTrackField.fileName => desktopTrackFileName(item),
      DesktopTrackField.time => '',
    }
        .trim()
        .toLowerCase();

/// 按 [sort] 排好的显示顺序：返回原列表的下标。空值总排在最后，值相同时保持原顺序；[sort] 为 null 时原样。
List<int> desktopTrackOrder(List<Map> items, DesktopTrackSort? sort) {
  final order = List<int>.generate(items.length, (i) => i);
  if (sort == null) return order;
  final dir = sort.descending ? -1 : 1;
  if (sort.field == DesktopTrackField.time) {
    final secs = [for (final it in items) _seconds(it['interval'])];
    order.sort((a, b) {
      final x = secs[a], y = secs[b];
      if ((x < 0) != (y < 0)) return x < 0 ? 1 : -1;
      final c = x.compareTo(y) * dir;
      return c != 0 ? c : a.compareTo(b);
    });
    return order;
  }
  final keys = [for (final it in items) _sortText(it, sort.field)];
  order.sort((a, b) {
    final x = keys[a], y = keys[b];
    if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
    final c = x.compareTo(y) * dir;
    return c != 0 ? c : a.compareTo(b);
  });
  return order;
}

/// 列显示或排序变了时重建表格：包住表头和行。
class DesktopTrackColumnsBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  const DesktopTrackColumnsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => SettingValueBuilder<dynamic>(
        settingKey: desktopTrackColumnsKey,
        builder: (context, _) => SettingValueBuilder<bool>(
          settingKey: 'list.isShowInterval',
          builder: (context, _) => Builder(builder: builder),
        ),
      );
}

/// 选择显示哪些列的菜单（表头右键或表头右端的按钮）。时长列写回「显示时长」设置。
Future<void> showDesktopTrackColumnsMenu(BuildContext context, Rect anchor, {bool timeAvailable = true}) async {
  final chosen = _chosenFields();
  final showTime = legacyTruthy(settingState.setting['list.isShowInterval']);
  final picked = await showIosPullDownMenu<DesktopTrackField>(
    context: context,
    anchor: anchor,
    sections: [
      IosMenuSection(title: i18n.t('desktop_columns'), [
        IosMenuItem(DesktopTrackField.title, _fieldLabel(DesktopTrackField.title), checked: true, disabled: true),
        for (final f in [DesktopTrackField.artist, DesktopTrackField.album])
          IosMenuItem(f, _fieldLabel(f), checked: chosen.contains(f)),
        if (timeAvailable) IosMenuItem(DesktopTrackField.time, _fieldLabel(DesktopTrackField.time), checked: showTime),
        IosMenuItem(DesktopTrackField.fileName, _fieldLabel(DesktopTrackField.fileName), checked: chosen.contains(DesktopTrackField.fileName)),
      ]),
    ],
  );
  if (picked == null || picked == DesktopTrackField.title) return;
  if (picked == DesktopTrackField.time) {
    updateSetting({'list.isShowInterval': !showTime});
    return;
  }
  final next = {...chosen};
  if (!next.remove(picked)) next.add(picked);
  updateSetting({desktopTrackColumnsKey: [for (final f in _optionalFields) if (next.contains(f)) f.name].join(',')});
}

/// 歌曲表格的列布局：表头与每一行共用，保证各列对齐（lists-and-tables.md › macOS）。
class _TrackLayout extends StatelessWidget {
  final DesktopTrackColumns columns;
  final Widget index;
  final Widget title;
  final Widget? artist;
  final Widget? album;
  final Widget? fileName;
  final Widget? time;
  final Widget trailing;
  const _TrackLayout({
    required this.columns,
    required this.index,
    required this.title,
    this.artist,
    this.album,
    this.fileName,
    this.time,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 44, child: Center(child: index)),
        Expanded(flex: 5, child: title),
        if (columns.artist) ...[const SizedBox(width: 16), Expanded(flex: 3, child: artist ?? const SizedBox())],
        if (columns.album) ...[const SizedBox(width: 16), Expanded(flex: 3, child: album ?? const SizedBox())],
        if (columns.fileName) ...[const SizedBox(width: 16), Expanded(flex: 3, child: fileName ?? const SizedBox())],
        if (columns.time) SizedBox(width: 64, child: Align(alignment: AlignmentDirectional.centerEnd, child: time)),
        SizedBox(width: 40, child: Center(child: trailing)),
      ]);
}

/// 表头：#、标题、歌手、专辑、文件名、时长。名词短语、不加标点（lists-and-tables.md › Best practices）。
/// 给了 [onSort] 时点列名排序（升序 → 降序 → 原顺序），当前排序列显示箭头；右键表头或点右端的按钮选择显示的列。
class DesktopTrackHeader extends StatelessWidget {
  final DesktopTrackColumns columns;
  final bool rank;
  final DesktopTrackSort? sort;
  final ValueChanged<DesktopTrackSort?>? onSort;

  /// 这张表能不能显示时长列（部分在线列表没有时长）。
  final bool timeAvailable;
  const DesktopTrackHeader({super.key, required this.columns, this.rank = false, this.sort, this.onSort, this.timeAvailable = true});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tokens = theme.tokens;
    Widget cell(DesktopTrackField field, {Widget? custom, AlignmentGeometry align = AlignmentDirectional.centerStart}) {
      final active = sort?.field == field;
      final color = active ? tokens.label : tokens.labelSecondary;
      final text = custom ?? MuseloText(_fieldLabel(field), size: 11, fontWeight: MuseloType.semibold, color: color, numberOfLines: 1);
      final content = Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: text),
        if (active) ...[
          const SizedBox(width: 4),
          Icon(sort!.descending ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_up, size: 10, color: color),
        ],
      ]);
      final onSort = this.onSort;
      if (onSort == null) return Align(alignment: align, child: content);
      return Align(
        alignment: align,
        child: DesktopTooltip(
          message: context.t('desktop_sort_by', {'name': _fieldLabel(field)}),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSort(DesktopTrackSort.next(sort, field)),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: content),
            ),
          ),
        ),
      );
    }

    void openMenu(Rect anchor) => showDesktopTrackColumnsMenu(context, anchor, timeAvailable: timeAvailable);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => openMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
      child: Container(
        height: desktopTrackHeaderHeight,
        margin: const EdgeInsets.symmetric(horizontal: desktopTableInset),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
        child: _TrackLayout(
          columns: columns,
          index: MuseloText('#', size: 11, fontWeight: MuseloType.semibold, color: tokens.labelSecondary, numberOfLines: 1),
          title: Padding(padding: const EdgeInsetsDirectional.only(start: 42), child: cell(DesktopTrackField.title)),
          artist: cell(DesktopTrackField.artist),
          album: cell(DesktopTrackField.album),
          fileName: cell(DesktopTrackField.fileName),
          time: cell(
            DesktopTrackField.time,
            align: AlignmentDirectional.centerEnd,
            custom: Semantics(
              label: _fieldLabel(DesktopTrackField.time),
              child: Icon(CupertinoIcons.clock, size: 12, color: sort?.field == DesktopTrackField.time ? tokens.label : tokens.labelSecondary),
            ),
          ),
          trailing: Builder(
            builder: (context) => DesktopIconButton(
              label: context.t('desktop_columns'),
              size: 24,
              onTap: () {
                final box = context.findRenderObject() as RenderBox?;
                if (box != null) openMenu(box.localToGlobal(Offset.zero) & box.size);
              },
              child: Icon(CupertinoIcons.slider_horizontal_3, size: 13, color: tokens.labelSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行歌曲：序号（播放中显示喇叭、悬停显示播放键）、封面与歌名、歌手、专辑、时长、悬停出现的「⋯」。
/// 交互见 [DesktopSongRow]：单击选中、双击 / 回车播放、右键菜单、⌘/Ctrl / Shift 单击多选。
class DesktopTrackRow extends StatelessWidget {
  final MusicInfo item;
  final int index;
  final DesktopTrackColumns columns;

  /// 正在播放；为 null 时按当前播放歌曲的 id 自动判断。
  final bool? active;

  /// 序号列显示的数字；默认 index + 1。表格排序后传原始位置，名次不随排序变。
  final int? number;

  /// 排行榜：序号即名次，前三名加粗。
  final bool rank;
  final bool showSource;
  final (String?, String)? quality;
  final bool selectMode;
  final bool isSelected;
  final bool dimmed;
  final VoidCallback onActivate;
  final void Function(Rect anchor) onContextMenu;
  final void Function(Rect anchor) onMore;
  final void Function(bool range)? onModifierTap;
  const DesktopTrackRow({
    super.key,
    required this.item,
    required this.index,
    required this.columns,
    this.active,
    this.number,
    this.rank = false,
    this.showSource = false,
    this.quality,
    required this.selectMode,
    required this.isSelected,
    this.dimmed = false,
    required this.onActivate,
    required this.onContextMenu,
    required this.onMore,
    this.onModifierTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: desktopTableInset - 8),
      child: Semantics(
        selected: selectMode ? isSelected : null,
        child: DesktopSongRow(
          item: item,
          selectMode: selectMode,
          radius: 6,
          // 隔行浅底（lists-and-tables.md › macOS：表格可以用交替行底色帮助横向对齐）。
          stripe: index.isOdd,
          onActivate: onActivate,
          onContextMenu: onContextMenu,
          onModifierTap: onModifierTap,
          builder: (context, hover, selected) => active != null
              ? _content(context, hover, selected, active!)
              : EventArgBuilder<dynamic>(
                  event: stateEvent,
                  eventName: 'playerMusicInfoChanged',
                  initialValue: () => playerState.musicInfo,
                  builder: (context, info) {
                    final id = (info as Map)['id'];
                    return _content(context, hover, selected, legacyTruthy(id) && id == item['id']);
                  },
                ),
        ),
      ),
    );
    return SizedBox(height: desktopTrackRowHeight, child: dimmed ? Opacity(opacity: 0.5, child: row) : row);
  }

  Widget _content(BuildContext context, bool hover, bool selected, bool active) {
    final theme = context.theme;
    final tokens = theme.tokens;
    final main = active ? tokens.accent : tokens.label;
    final secondary = active ? tokens.accent.withValues(alpha: 0.8) : tokens.labelSecondary;
    final meta = item['meta'] is Map ? item['meta'] as Map : const {};
    final album = meta['albumName']?.toString() ?? '';
    final singer = item['singer']?.toString() ?? '';
    final (qType, qText) = quality ?? (null, '');
    final multiChecked = selectMode && isSelected;

    final Widget indexCell;
    if (selectMode) {
      indexCell = Icon(
        multiChecked ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
        size: 18,
        color: multiChecked ? tokens.accent : tokens.labelTertiary,
      );
    } else if (hover) {
      indexCell = DesktopIconButton(
        label: context.t('play'),
        size: 26,
        onTap: onActivate,
        child: Icon(CupertinoIcons.play_fill, size: 13, color: main),
      );
    } else if (active) {
      indexCell = Icon(CupertinoIcons.speaker_2_fill, size: 14, color: tokens.accent);
    } else {
      final n = number ?? index + 1;
      final top = rank && n <= 3;
      indexCell = MuseloText(
        '$n',
        size: 12,
        numberOfLines: 1,
        fontWeight: top ? MuseloType.bold : null,
        color: top ? tokens.label : tokens.labelTertiary,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      );
    }

    final badges = <Widget>[
      if (qType != null) MuseloBadge(qText, type: qType),
      if (showSource) MuseloBadge((item['source']?.toString() ?? '').toUpperCase(), type: 'tertiary'),
    ];
    final title = Row(children: [
      SongArtwork(musicInfo: item, size: 30),
      const SizedBox(width: 12),
      Expanded(
        child: columns.artist
            ? Row(children: [
                Flexible(child: MuseloText(item['name']?.toString() ?? '', size: 14, numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null)),
                if (badges.isNotEmpty) const SizedBox(width: 6),
                ...badges,
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                MuseloText(item['name']?.toString() ?? '', size: 14, numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null),
                Row(children: [
                  ...badges,
                  Flexible(
                    child: SingerLink(
                      musicInfo: item,
                      builder: (context, hover) => MuseloText(singer, size: 12, numberOfLines: 1, color: hover ? tokens.accent : secondary),
                    ),
                  ),
                ]),
              ]),
      ),
    ]);

    final showMore = !selectMode && (hover || selected);
    return _TrackLayout(
      columns: columns,
      index: indexCell,
      title: title,
      // 歌手名是链接：点了打开歌手页（悬停变强调色），点行的其它地方仍是选中 / 双击播放。
      artist: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SingerLink(
          musicInfo: item,
          builder: (context, hover) => MuseloText(singer, size: 13, numberOfLines: 1, color: hover ? tokens.accent : secondary),
        ),
      ),
      album: MuseloText(album, size: 13, numberOfLines: 1, color: active ? secondary : tokens.labelSecondary),
      fileName: columns.fileName
          ? MuseloText(desktopTrackFileName(item), size: 13, numberOfLines: 1, color: active ? secondary : tokens.labelTertiary)
          : null,
      time: MuseloText(
        item['interval']?.toString() ?? '',
        size: 12,
        numberOfLines: 1,
        color: active ? secondary : tokens.labelTertiary,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      trailing: Opacity(
        opacity: showMore ? 1 : 0,
        child: IgnorePointer(
          ignoring: !showMore,
          child: Builder(
            builder: (context) => DesktopIconButton(
              label: '${context.t('list_more')} ${item['name'] ?? ''}',
              size: 26,
              onTap: () {
                final box = context.findRenderObject() as RenderBox?;
                if (box != null) onMore(box.localToGlobal(Offset.zero) & box.size);
              },
              child: Icon(CupertinoIcons.ellipsis, size: 15, color: tokens.labelSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

final Map<String, DesktopTrackSort> _sorts = {};

/// 每张表按 [key] 记住自己的排序：离开页面再回来仍按原样排；重启应用后恢复原顺序。
DesktopTrackSort? desktopTrackSortOf(String key) => _sorts[key];

void setDesktopTrackSort(String key, DesktopTrackSort? sort) {
  if (sort == null) {
    _sorts.remove(key);
  } else {
    _sorts[key] = sort;
  }
}
