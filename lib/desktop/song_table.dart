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
import 'shell/controls.dart';
import 'song_row.dart';
import '../components/common/singer_link.dart';

/// 桌面歌曲表格的行高。比手机的 60pt 列表行紧凑，仍留出 30pt 封面。
const double desktopTrackRowHeight = 44;

/// 表头高度。
const double desktopTrackHeaderHeight = 30;

/// 表格左右留白，与页面标题对齐。
const double desktopTableInset = 20;

/// 按内容区宽度决定显示哪些列：窄了先收起专辑，再收起歌手（歌手改到歌名下面）。
class DesktopTrackColumns {
  final bool artist;
  final bool album;
  final bool time;
  const DesktopTrackColumns({required this.artist, required this.album, required this.time});

  factory DesktopTrackColumns.of(double width, {bool time = true}) =>
      DesktopTrackColumns(artist: width >= 560, album: width >= 780, time: time);
}

/// 歌曲表格的列布局：表头与每一行共用，保证各列对齐（lists-and-tables.md › macOS）。
class _TrackLayout extends StatelessWidget {
  final DesktopTrackColumns columns;
  final Widget index;
  final Widget title;
  final Widget? artist;
  final Widget? album;
  final Widget? time;
  final Widget trailing;
  const _TrackLayout({
    required this.columns,
    required this.index,
    required this.title,
    this.artist,
    this.album,
    this.time,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 44, child: Center(child: index)),
        Expanded(flex: 5, child: title),
        if (columns.artist) ...[const SizedBox(width: 16), Expanded(flex: 3, child: artist ?? const SizedBox())],
        if (columns.album) ...[const SizedBox(width: 16), Expanded(flex: 3, child: album ?? const SizedBox())],
        if (columns.time) SizedBox(width: 64, child: Align(alignment: AlignmentDirectional.centerEnd, child: time)),
        SizedBox(width: 40, child: Center(child: trailing)),
      ]);
}

/// 表头：#、标题、歌手、专辑、时长。名词短语、不加标点（lists-and-tables.md › Best practices）。
class DesktopTrackHeader extends StatelessWidget {
  final DesktopTrackColumns columns;
  final bool rank;
  const DesktopTrackHeader({super.key, required this.columns, this.rank = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget label(String text) => MuseloText(text, size: 11, fontWeight: MuseloType.semibold, color: theme.tokens.labelSecondary, numberOfLines: 1);
    return Container(
      height: desktopTrackHeaderHeight,
      margin: const EdgeInsets.symmetric(horizontal: desktopTableInset),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: theme.tokens.separator, width: 0.5))),
      child: _TrackLayout(
        columns: columns,
        index: label('#'),
        title: Padding(padding: const EdgeInsetsDirectional.only(start: 42), child: label(context.t('desktop_col_title'))),
        artist: label(context.t('desktop_col_artist')),
        album: label(context.t('desktop_col_album')),
        time: Icon(CupertinoIcons.clock, size: 12, color: theme.tokens.labelSecondary),
        trailing: const SizedBox(),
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
      final top = rank && index < 3;
      indexCell = MuseloText(
        '${index + 1}',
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
