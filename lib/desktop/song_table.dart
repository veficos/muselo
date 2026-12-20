import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show DragStartBehavior;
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
import '../utils/pixel_ratio.dart' show setDesktopSpText;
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

/// 列宽存在这个设置里，按表格类型分开（如 `mylist`、`online`、`local`）：
/// `类型=artist:180,album:160;类型=…`。没拖过的列按比例分配宽度（随窗口伸缩），拖过之后记住像素宽度。
const desktopTrackColumnWidthsKey = 'desktop.trackColumnWidths';

/// 没有指定表格类型时共用的列宽。
const desktopTrackDefaultTable = 'default';

/// 各列的最小宽度：标题列含 30pt 封面，至少还要放下几个字；其余列至少放下列名。
const double _minTitleWidth = 160;
const Map<DesktopTrackField, double> _minWidths = {
  DesktopTrackField.artist: 72,
  DesktopTrackField.album: 72,
  DesktopTrackField.fileName: 90,
};

/// 固定列：序号 44、时长 64、行尾「⋯」40；可选列之间留 16 的间距。
const double _indexWidth = 44;
const double _timeWidth = 64;
const double _trailingWidth = 40;
const double _columnGap = 16;

/// 拖动表头分隔线时的临时列宽（所有表格类型）；松手后写进设置并清空。拖动中只重建表格，不反复写设置。
final ValueNotifier<Map<String, Map<DesktopTrackField, double>>?> _liveWidths = ValueNotifier(null);

/// 解析 [desktopTrackColumnWidthsKey] 的值；格式不对的部分忽略。
Map<String, Map<DesktopTrackField, double>> parseDesktopTrackColumnWidths(Object? raw) {
  final result = <String, Map<DesktopTrackField, double>>{};
  if (raw is! String || raw.isEmpty) return result;
  for (final table in raw.split(';')) {
    final eq = table.indexOf('=');
    if (eq <= 0) continue;
    final widths = <DesktopTrackField, double>{};
    for (final pair in table.substring(eq + 1).split(',')) {
      final kv = pair.split(':');
      if (kv.length != 2) continue;
      final field = _optionalFields.where((f) => f.name == kv[0].trim()).firstOrNull;
      final w = double.tryParse(kv[1].trim());
      if (field != null && w != null && w.isFinite && w > 0) widths[field] = w;
    }
    if (widths.isNotEmpty) result[table.substring(0, eq).trim()] = widths;
  }
  return result;
}

/// [parseDesktopTrackColumnWidths] 的逆操作。
String serializeDesktopTrackColumnWidths(Map<String, Map<DesktopTrackField, double>> all) => [
      for (final MapEntry(key: table, value: widths) in all.entries)
        if (widths.isNotEmpty)
          '$table=${[for (final f in _optionalFields) if (widths[f] != null) '${f.name}:${widths[f]!.round()}'].join(',')}',
    ].join(';');

Map<String, Map<DesktopTrackField, double>> _allWidths() =>
    _liveWidths.value ?? parseDesktopTrackColumnWidths(settingState.setting[desktopTrackColumnWidthsKey]);

/// 显示哪些列：用户选中的列，再按内容区宽度从低优先级（文件名 → 专辑 → 歌手）往高收起；
/// 歌手列收起时歌手名移到歌名下面。还带着这类表格记住的列宽（[widths]），表头和行按同一份宽度排列。
class DesktopTrackColumns {
  final bool artist;
  final bool album;
  final bool time;
  final bool fileName;

  /// 表格类型：列宽按它分开记住。
  final String table;

  /// 用户拖过的列宽；没有的列按比例分配。
  final Map<DesktopTrackField, double> widths;
  const DesktopTrackColumns({
    required this.artist,
    required this.album,
    required this.time,
    this.fileName = false,
    this.table = desktopTrackDefaultTable,
    this.widths = const {},
  });

  /// [time] 为调用方是否允许时长列（例如部分在线列表没有时长）；还要「显示时长」设置开着。
  /// [table] 为表格类型，列宽按类型分开记住。
  factory DesktopTrackColumns.of(double width, {bool time = true, String table = desktopTrackDefaultTable}) {
    final chosen = _chosenFields();
    final showTime = time && legacyTruthy(settingState.setting['list.isShowInterval']);
    final widths = _allWidths()[table] ?? const <DesktopTrackField, double>{};
    // 序号 44 + 「⋯」40 + 标题至少约 300（含封面）+ 时长 64；每多一列约 156（含间距），拖过的列按实际宽度。
    var room = width - 44 - 40 - 300 - (showTime ? 64 : 0) + 140;
    bool take(DesktopTrackField f) {
      final need = (widths[f] ?? 140) + _columnGap;
      if (!chosen.contains(f) || room < need) return false;
      room -= need;
      return true;
    }
    final artist = take(DesktopTrackField.artist);
    final album = take(DesktopTrackField.album);
    final fileName = take(DesktopTrackField.fileName);
    return DesktopTrackColumns(artist: artist, album: album, time: showTime, fileName: fileName, table: table, widths: widths);
  }

  /// 显示中的可选列，从左到右。
  List<DesktopTrackField> get optional => [
        if (artist) DesktopTrackField.artist,
        if (album) DesktopTrackField.album,
        if (fileName) DesktopTrackField.fileName,
      ];
}

/// 一行在给定总宽度下各列的实际宽度：表头与每一行共用，保证各列对齐。
class DesktopTrackGeometry {
  final double title;

  /// 显示中的可选列宽度，按从左到右的顺序。
  final Map<DesktopTrackField, double> widths;
  final bool time;
  const DesktopTrackGeometry({required this.title, required this.widths, required this.time});

  /// [field] 列的左边缘（相对行的左边）。标题列从序号列之后开始。
  double startOf(DesktopTrackField field) {
    var x = _indexWidth + title;
    for (final MapEntry(key: f, value: w) in widths.entries) {
      x += _columnGap;
      if (f == field) return x;
      x += w;
    }
    return x;
  }

  /// 按总宽度 [width] 分配：拖过的列用记住的宽度，其余可选列按「标题 5 : 其余各 3」的比例；
  /// 标题列占剩下的空间但不少于最小宽度——不够时按各列富余宽度收窄，仍不够再整体等比缩小，不会溢出。
  factory DesktopTrackGeometry.of(double width, DesktopTrackColumns columns) {
    final fields = columns.optional;
    final avail = width - _indexWidth - (columns.time ? _timeWidth : 0) - _trailingWidth - _columnGap * fields.length;
    final flex = fields.isEmpty ? 0.0 : avail * 3 / (5 + 3 * fields.length);
    final widths = <DesktopTrackField, double>{
      for (final f in fields) f: (columns.widths[f] ?? flex).clamp(_minWidths[f]!, double.infinity),
    };
    double sum() => widths.values.fold(0.0, (a, b) => a + b);
    var overflow = _minTitleWidth - (avail - sum());
    if (overflow > 0 && widths.isNotEmpty) {
      final slack = {for (final f in fields) f: widths[f]! - _minWidths[f]!};
      final totalSlack = slack.values.fold(0.0, (a, b) => a + b);
      if (totalSlack > 0) {
        final k = (overflow / totalSlack).clamp(0.0, 1.0);
        for (final f in fields) {
          widths[f] = widths[f]! - slack[f]! * k;
        }
      }
      final s = sum();
      final room = avail < 0 ? 0.0 : avail;
      if (s > room && s > 0) {
        for (final f in fields) {
          widths[f] = widths[f]! * room / s;
        }
      }
    }
    final title = avail - sum();
    return DesktopTrackGeometry(title: title < 0 ? 0 : title, widths: widths, time: columns.time);
  }
}

/// 表格的排序：只改变显示顺序，不改动歌单本身。
class DesktopTrackSort {
  final DesktopTrackField field;
  final bool descending;
  const DesktopTrackSort(this.field, {this.descending = false});

  /// 点表头：换一列时按该列升序，再点同一列在升序 / 降序之间切换（与 Finder、音乐 App 一致）。
  /// 恢复原顺序改由表头右键菜单的「默认顺序」。
  static DesktopTrackSort next(DesktopTrackSort? current, DesktopTrackField field) {
    if (current == null || current.field != field) return DesktopTrackSort(field);
    return DesktopTrackSort(field, descending: !current.descending);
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

/// 列显示、列宽或排序变了时重建表格：包住表头和行。
class DesktopTrackColumnsBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  const DesktopTrackColumnsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => SettingValueBuilder<dynamic>(
        settingKey: desktopTrackColumnsKey,
        builder: (context, _) => SettingValueBuilder<bool>(
          settingKey: 'list.isShowInterval',
          builder: (context, _) => SettingValueBuilder<dynamic>(
            settingKey: desktopTrackColumnWidthsKey,
            builder: (context, _) => ValueListenableBuilder<Object?>(
              valueListenable: _liveWidths,
              builder: (context, _, _) => Builder(builder: builder),
            ),
          ),
        ),
      );
}

/// 表头右键菜单里「默认顺序」的 id（其余项的 id 是列）。
const _defaultOrderId = '_defaultOrder';

/// 表头菜单：选择显示哪些列（表头右键或表头右端的按钮），时长列写回「显示时长」设置。
/// 给了 [onDefaultOrder] 时另有「默认顺序」一项（[sorted] 为 false 时不可用）：点表头只在升序 / 降序之间切换，
/// 回到原顺序走这里（与 Finder、音乐 App 的「排序方式 › 无」同类）。
Future<void> showDesktopTrackColumnsMenu(
  BuildContext context,
  Rect anchor, {
  bool timeAvailable = true,
  bool sorted = false,
  VoidCallback? onDefaultOrder,
}) async {
  final chosen = _chosenFields();
  final showTime = legacyTruthy(settingState.setting['list.isShowInterval']);
  final picked = await showIosPullDownMenu<Object>(
    context: context,
    anchor: anchor,
    sections: [
      if (onDefaultOrder != null)
        IosMenuSection([IosMenuItem<Object>(_defaultOrderId, i18n.t('desktop_sort_default'), checked: !sorted, disabled: !sorted)]),
      IosMenuSection(title: i18n.t('desktop_columns'), [
        IosMenuItem<Object>(DesktopTrackField.title, _fieldLabel(DesktopTrackField.title), checked: true, disabled: true),
        for (final f in [DesktopTrackField.artist, DesktopTrackField.album])
          IosMenuItem<Object>(f, _fieldLabel(f), checked: chosen.contains(f)),
        if (timeAvailable) IosMenuItem<Object>(DesktopTrackField.time, _fieldLabel(DesktopTrackField.time), checked: showTime),
        IosMenuItem<Object>(DesktopTrackField.fileName, _fieldLabel(DesktopTrackField.fileName), checked: chosen.contains(DesktopTrackField.fileName)),
      ]),
    ],
  );
  if (picked == _defaultOrderId) {
    onDefaultOrder?.call();
    return;
  }
  if (picked is! DesktopTrackField || picked == DesktopTrackField.title) return;
  if (picked == DesktopTrackField.time) {
    updateSetting({'list.isShowInterval': !showTime});
    return;
  }
  final next = {...chosen};
  if (!next.remove(picked)) next.add(picked);
  updateSetting({desktopTrackColumnsKey: [for (final f in _optionalFields) if (next.contains(f)) f.name].join(',')});
}

/// 桌面专用字号（桌面 pt，不走手机 → 桌面曲线）：合进 MuseloText 的 style，覆盖它按手机字号算的大小。
TextStyle _desktopText(double pt, [TextStyle? extra]) => TextStyle(fontSize: setDesktopSpText(pt)).merge(extra);

/// 歌曲表格的列布局：表头与每一行共用 [DesktopTrackGeometry]，保证各列对齐（lists-and-tables.md › macOS）。
class _TrackLayout extends StatelessWidget {
  final DesktopTrackColumns columns;
  final Widget index;
  final Widget title;
  final Widget? artist;
  final Widget? album;
  final Widget? fileName;
  final Widget? time;
  final Widget trailing;

  /// 表头在列之间叠加分隔线（拖动调整列宽）。
  final Widget Function(DesktopTrackGeometry geometry)? overlay;
  const _TrackLayout({
    required this.columns,
    required this.index,
    required this.title,
    this.artist,
    this.album,
    this.fileName,
    this.time,
    required this.trailing,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final g = DesktopTrackGeometry.of(constraints.maxWidth, columns);
        Widget optional(DesktopTrackField f, Widget? child) => SizedBox(width: g.widths[f], child: child ?? const SizedBox());
        final row = Row(children: [
          SizedBox(width: _indexWidth, child: Center(child: index)),
          SizedBox(width: g.title, child: title),
          for (final f in g.widths.keys) ...[
            const SizedBox(width: _columnGap),
            optional(f, switch (f) {
              DesktopTrackField.artist => artist,
              DesktopTrackField.album => album,
              DesktopTrackField.fileName => fileName,
              _ => null,
            }),
          ],
          if (columns.time) SizedBox(width: _timeWidth, child: Align(alignment: AlignmentDirectional.centerEnd, child: time)),
          SizedBox(width: _trailingWidth, child: Center(child: trailing)),
        ]);
        final over = overlay;
        if (over == null) return row;
        return Stack(fit: StackFit.expand, children: [row, over(g)]);
      });
}

/// 表头：#、标题、歌手、专辑、文件名、时长。名词短语、不加标点（lists-and-tables.md › Best practices）。
/// 给了 [onSort] 时点列名排序（升序 ⇄ 降序），当前排序列显示箭头；右键表头或点右端的按钮选择显示的列，
/// 右键菜单里的「默认顺序」恢复原顺序。可选列左侧的分隔线可拖动调整列宽（双击恢复按比例分配）。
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
      final text = custom ??
          MuseloText(_fieldLabel(field), fontWeight: MuseloType.semibold, color: color, numberOfLines: 1, style: _desktopText(11));
      final content = Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: text),
        if (active) ...[
          const SizedBox(width: 4),
          Icon(sort!.descending ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_up, size: 10, color: color),
        ],
      ]);
      final onSort = this.onSort;
      if (onSort == null) return Align(alignment: align, child: content);
      // 表头不是链接：保持箭头指针（手形只用于链接）。
      return Align(
        alignment: align,
        child: DesktopTooltip(
          message: context.t('desktop_sort_by', {'name': _fieldLabel(field)}),
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSort(DesktopTrackSort.next(sort, field)),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: content),
            ),
          ),
        ),
      );
    }

    final onSort = this.onSort;
    void openMenu(Rect anchor) => showDesktopTrackColumnsMenu(
          context,
          anchor,
          timeAvailable: timeAvailable,
          sorted: sort != null,
          onDefaultOrder: onSort == null ? null : () => onSort(null),
        );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => openMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
      child: Container(
        height: desktopTrackHeaderHeight,
        // 与行（DesktopTrackRow 两侧留 desktopTableInset - 8）同宽，表头各列与行的各列逐像素对齐。
        margin: const EdgeInsets.symmetric(horizontal: desktopTableInset - 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
        child: _TrackLayout(
          columns: columns,
          index: MuseloText('#', fontWeight: MuseloType.semibold, color: tokens.labelSecondary, numberOfLines: 1, style: _desktopText(11)),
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
          overlay: (g) => Stack(children: [
            for (final f in g.widths.keys)
              PositionedDirectional(
                start: g.startOf(f) - _columnGap / 2 - _ColumnDivider.hitWidth / 2,
                top: 0,
                bottom: 0,
                width: _ColumnDivider.hitWidth,
                child: _ColumnDivider(columns: columns, geometry: g, field: f),
              ),
          ]),
        ),
      ),
    );
  }
}

/// 表头里可选列左侧的分隔线：左右拖动在相邻两列之间挪动边界（左列变宽、右列变窄，其它列不动；
/// 左边是标题列时由标题列吸收），两列都不小于最小宽度；松手后按表格类型记住列宽。双击恢复按比例分配。
/// 指针为「调整列宽」形状。
class _ColumnDivider extends StatefulWidget {
  final DesktopTrackColumns columns;
  final DesktopTrackGeometry geometry;
  final DesktopTrackField field;
  const _ColumnDivider({required this.columns, required this.geometry, required this.field});

  static const double hitWidth = 9;

  @override
  State<_ColumnDivider> createState() => _ColumnDividerState();
}

class _ColumnDividerState extends State<_ColumnDivider> {
  bool _hover = false;
  bool _dragging = false;

  /// 按下时的各列宽度（把按比例分配的列也定成像素宽度）与标题列宽度。
  Map<DesktopTrackField, double> _start = const {};
  double _startTitle = 0;
  double _dx = 0;

  /// 分隔线左边的列；null 表示标题列。
  DesktopTrackField? get _left {
    final keys = widget.geometry.widths.keys.toList();
    final i = keys.indexOf(widget.field);
    return i > 0 ? keys[i - 1] : null;
  }

  void _onStart(DragStartDetails _) {
    _start = Map.of(widget.geometry.widths);
    _startTitle = widget.geometry.title;
    _dx = 0;
    setState(() => _dragging = true);
  }

  void _onUpdate(DragUpdateDetails d) {
    // 从右到左的语言里列从右往左排，拖动方向相反。
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _dx += rtl ? -d.delta.dx : d.delta.dx;
    final right = widget.field;
    final left = _left;
    final rightW = _start[right]!;
    final leftW = left == null ? _startTitle : _start[left]!;
    final leftMin = left == null ? _minTitleWidth : _minWidths[left]!;
    final maxDx = rightW - _minWidths[right]!;
    final minDx = -(leftW - leftMin);
    final dx = maxDx < minDx ? 0.0 : _dx.clamp(minDx, maxDx);
    final table = widget.columns.table;
    final all = {..._allWidths()};
    all[table] = {
      ...?all[table],
      ..._start,
      right: rightW - dx,
    };
    if (left != null) all[table]![left] = leftW + dx;
    _liveWidths.value = all;
  }

  void _commit() {
    final live = _liveWidths.value;
    if (live != null) updateSetting({desktopTrackColumnWidthsKey: serializeDesktopTrackColumnWidths(live)});
    _liveWidths.value = null;
    if (mounted) setState(() => _dragging = false);
  }

  /// 双击：这一列不再记住宽度，回到按比例分配。
  void _reset() {
    final all = {..._allWidths()};
    final table = widget.columns.table;
    final widths = {...?all[table]}..remove(widget.field);
    if (widths.isEmpty) {
      all.remove(table);
    } else {
      all[table] = widths;
    }
    updateSetting({desktopTrackColumnWidthsKey: serializeDesktopTrackColumnWidths(all)});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final strong = _hover || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: _onStart,
        onHorizontalDragUpdate: _onUpdate,
        onHorizontalDragEnd: (_) => _commit(),
        onHorizontalDragCancel: _commit,
        onDoubleTap: _reset,
        child: Center(
          child: Container(
            width: strong ? 1 : 0.5,
            height: 14,
            color: strong ? tokens.labelTertiary : tokens.separator,
          ),
        ),
      ),
    );
  }
}

/// 一行歌曲：序号（播放中显示喇叭、悬停显示播放键）、封面与歌名、歌手、专辑、时长、悬停出现的「⋯」。
/// 交互见 [DesktopSongRow]：单击选中、双击 / 回车播放、右键菜单、⌘/Ctrl / Shift 单击与 Shift + ↑/↓ 高亮多选、⌘A 全选。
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

  /// 勾选模式（[selectMode]）下的修饰键单击；不在勾选模式时修饰键单击只改变高亮选中。
  final void Function(bool range)? onModifierTap;

  /// 表格的显示顺序（排序后的列表），用于 Shift 连选、Shift + ↑/↓ 与 ⌘A / Ctrl+A 全选。
  final List<MusicInfo>? rows;

  /// 右键（或菜单键）的行属于多行高亮选中时，菜单作用于整组选中：收到按显示顺序排列的选中歌曲。
  /// 为空时只对右键的那一行弹 [onContextMenu]。
  final void Function(List<MusicInfo> selection, Rect anchor)? onSelectionContextMenu;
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
    this.rows,
    this.onSelectionContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final multiMenu = onSelectionContextMenu;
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
          rows: rows,
          onSelectionContextMenu: multiMenu == null ? null : (selection, anchor) => multiMenu(selection.cast<MusicInfo>(), anchor),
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
        numberOfLines: 1,
        fontWeight: top ? MuseloType.bold : null,
        color: top ? tokens.label : tokens.labelTertiary,
        style: _desktopText(12, const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
      );
    }

    final badges = <Widget>[
      if (qType != null) MuseloBadge(qText, type: qType),
      if (showSource) MuseloSourceBadge(item['source']?.toString(), type: 'tertiary'),
    ];
    final title = Row(children: [
      SongArtwork(musicInfo: item, size: 30),
      const SizedBox(width: 12),
      Expanded(
        child: columns.artist
            ? Row(children: [
                Flexible(child: MuseloText(item['name']?.toString() ?? '', numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null, style: _desktopText(13))),
                if (badges.isNotEmpty) const SizedBox(width: 6),
                ...badges,
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                MuseloText(item['name']?.toString() ?? '', numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null, style: _desktopText(13)),
                Row(children: [
                  ...badges,
                  Flexible(
                    child: SingerLink(
                      musicInfo: item,
                      builder: (context, hover) => MuseloText(singer, numberOfLines: 1, color: hover ? tokens.accent : secondary, style: _desktopText(11)),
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
          builder: (context, hover) => MuseloText(singer, numberOfLines: 1, color: hover ? tokens.accent : secondary, style: _desktopText(13)),
        ),
      ),
      album: MuseloText(album, numberOfLines: 1, color: active ? secondary : tokens.labelSecondary, style: _desktopText(13)),
      fileName: columns.fileName
          ? MuseloText(desktopTrackFileName(item), numberOfLines: 1, color: active ? secondary : tokens.labelTertiary, style: _desktopText(13))
          : null,
      time: MuseloText(
        item['interval']?.toString() ?? '',
        numberOfLines: 1,
        color: active ? secondary : tokens.labelTertiary,
        style: _desktopText(13, const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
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
