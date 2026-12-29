import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/foundation.dart' show listEquals;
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
import '../components/common/album_link.dart';

// 桌面歌曲表格：列的选择、顺序与宽度（持久化到设置）、排序，以及表头和行的布局。
// 表头与每一行都按同一份 [DesktopTrackGeometry] 排列，保证各列逐像素对齐。

/// 桌面歌曲表格的行高。比手机的 60pt 列表行紧凑，仍能放下 30pt 封面。
const double desktopTrackRowHeight = 44;

/// 表头高度。
const double desktopTrackHeaderHeight = 30;

/// 表格左右留白，与页面标题对齐。
const double desktopTableInset = 20;

/// 表格的列。标题总是显示；歌手、专辑由用户在表头菜单选择，时长跟随「显示时长」设置，文件名跟随「显示文件名」设置。
enum DesktopTrackField { title, artist, album, time, fileName }

/// 设置键：用户选择显示的歌手、专辑列（逗号分隔的列名）。
const desktopTrackColumnsKey = 'desktop.trackColumns';

/// 设置键「搜索与列表 › 显示文件名」：控制文件名列是否显示，表头菜单与设置页共用。
const showFileNameSettingKey = 'list.isShowFileName';

/// 可选列（可显示 / 隐藏、可调整宽度）。
const _optionalFields = [DesktopTrackField.artist, DesktopTrackField.album, DesktopTrackField.fileName];

/// 用户选择要显示的可选列（还未按宽度收起）；歌手、专辑缺省时都显示。
Set<DesktopTrackField> _chosenFields() {
  final raw = settingState.setting[desktopTrackColumnsKey];
  final names = (raw is String ? raw : 'artist,album').split(',').map((e) => e.trim()).toSet();
  return {
    for (final f in const [DesktopTrackField.artist, DesktopTrackField.album]) if (names.contains(f.name)) f,
    if (legacyTruthy(settingState.setting[showFileNameSettingKey])) DesktopTrackField.fileName,
  };
}

/// 设置键：列的左右顺序（逗号分隔，含全部列）；空值表示默认顺序。用户在表头拖动列名调整。
const desktopTrackColumnOrderKey = 'desktop.trackColumnOrder';

/// 默认列顺序：标题、歌手、专辑、文件名、时长。
const desktopTrackDefaultOrder = [
  DesktopTrackField.title,
  DesktopTrackField.artist,
  DesktopTrackField.album,
  DesktopTrackField.fileName,
  DesktopTrackField.time,
];

/// 解析 [desktopTrackColumnOrderKey] 的值：未知或重复的列名忽略，缺少的列按默认顺序补在后面，结果总是包含全部列。
List<DesktopTrackField> parseDesktopTrackColumnOrder(Object? raw) {
  final order = <DesktopTrackField>[];
  if (raw is String) {
    for (final name in raw.split(',')) {
      final f = DesktopTrackField.values.where((f) => f.name == name.trim()).firstOrNull;
      if (f != null && !order.contains(f)) order.add(f);
    }
  }
  for (final f in desktopTrackDefaultOrder) {
    if (!order.contains(f)) order.add(f);
  }
  return order;
}

/// [parseDesktopTrackColumnOrder] 的逆操作；等于默认顺序时存为空串。
String serializeDesktopTrackColumnOrder(List<DesktopTrackField> order) {
  final full = parseDesktopTrackColumnOrder(order.map((f) => f.name).join(','));
  return listEquals(full, desktopTrackDefaultOrder) ? '' : full.map((f) => f.name).join(',');
}

/// 拖动表头调整列顺序时的临时顺序；松手后写入设置并清空。
final ValueNotifier<List<DesktopTrackField>?> _liveOrder = ValueNotifier(null);

/// 当前生效的列顺序：拖动中的临时顺序优先，否则取设置。
List<DesktopTrackField> _currentOrder() => _liveOrder.value ?? parseDesktopTrackColumnOrder(settingState.setting[desktopTrackColumnOrderKey]);

/// 把 [field] 移到 [visible]（当前显示的列，按顺序）中的第 [index] 位，返回新的完整顺序；隐藏的列留在原来的相对位置。
List<DesktopTrackField> moveDesktopTrackColumn(List<DesktopTrackField> order, List<DesktopTrackField> visible, DesktopTrackField field, int index) {
  final others = [for (final f in visible) if (f != field) f];
  final next = [for (final f in order) if (f != field) f];
  if (others.isEmpty) return order;
  final i = index.clamp(0, others.length);
  if (i < others.length) {
    next.insert(next.indexOf(others[i]), field);
  } else {
    next.insert(next.indexOf(others.last) + 1, field);
  }
  return next;
}

String _fieldLabel(DesktopTrackField f) => switch (f) {
      DesktopTrackField.title => i18n.t('desktop_col_title'),
      DesktopTrackField.artist => i18n.t('desktop_col_artist'),
      DesktopTrackField.album => i18n.t('desktop_col_album'),
      DesktopTrackField.time => i18n.t('desktop_col_time'),
      DesktopTrackField.fileName => i18n.t('desktop_col_file_name'),
    };

/// 设置键：列宽，按表格类型（如 `mylist`、`online`、`local`）分别保存，格式为 `类型=artist:180,album:160;类型=…`。
/// 没拖过的列按比例分配宽度（随窗口伸缩），拖过之后记住像素宽度。
const desktopTrackColumnWidthsKey = 'desktop.trackColumnWidths';

/// 未指定表格类型时共用的列宽分组。
const desktopTrackDefaultTable = 'default';

/// 各列的最小宽度：标题列至少放下几个字，其余列至少放下列名。
const double _minTitleWidth = 120;
const Map<DesktopTrackField, double> _minWidths = {
  DesktopTrackField.artist: 72,
  DesktopTrackField.album: 72,
  DesktopTrackField.fileName: 90,
};

/// 固定列宽：序号 44、封面 42（30pt 封面加 12 间距）、时长 64、行尾「⋯」40；相邻列之间留 16 的间距。
/// 封面紧跟序号固定在最左，不随标题列移动（拖动调整列顺序时标题列可以排到别处）。
const double _indexWidth = 44;
const double _artworkWidth = 42;
const double _timeWidth = 64;
const double _trailingWidth = 40;
const double _columnGap = 16;

/// 拖动表头分隔线时的临时列宽（所有表格类型）；松手后写入设置并清空。拖动中只重建表格，不反复写设置。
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

/// [parseDesktopTrackColumnWidths] 的逆操作，宽度取整。
String serializeDesktopTrackColumnWidths(Map<String, Map<DesktopTrackField, double>> all) => [
      for (final MapEntry(key: table, value: widths) in all.entries)
        if (widths.isNotEmpty)
          '$table=${[for (final f in _optionalFields) if (widths[f] != null) '${f.name}:${widths[f]!.round()}'].join(',')}',
    ].join(';');

/// 当前生效的全部列宽：拖动中的临时值优先，否则取设置。
Map<String, Map<DesktopTrackField, double>> _allWidths() =>
    _liveWidths.value ?? parseDesktopTrackColumnWidths(settingState.setting[desktopTrackColumnWidthsKey]);

/// 实际显示哪些列：在用户选择的列中，按内容区宽度从低优先级往高（文件名 → 专辑 → 歌手）收起放不下的列；
/// 歌手列收起时歌手名移到歌名下方。同时携带这类表格记住的列宽 [widths] 和列顺序，表头与行据此统一排列。
class DesktopTrackColumns {
  final bool artist;
  final bool album;
  final bool time;
  final bool fileName;

  /// 表格类型，列宽按它分别记住。
  final String table;

  /// 用户拖过的列宽；未记录的列按比例分配。
  final Map<DesktopTrackField, double> widths;

  /// 全部列的左右顺序（含隐藏的列）。
  final List<DesktopTrackField> order;
  const DesktopTrackColumns({
    required this.artist,
    required this.album,
    required this.time,
    this.fileName = false,
    this.table = desktopTrackDefaultTable,
    this.widths = const {},
    this.order = desktopTrackDefaultOrder,
  });

  /// 按内容区宽度 [width] 计算。[time] 表示调用方的数据是否有时长（部分在线列表没有），还需「显示时长」设置开启。
  /// [table] 为表格类型，决定使用哪组列宽。
  factory DesktopTrackColumns.of(double width, {bool time = true, String table = desktopTrackDefaultTable}) {
    final chosen = _chosenFields();
    final showTime = time && legacyTruthy(settingState.setting['list.isShowInterval']);
    final widths = _allWidths()[table] ?? const <DesktopTrackField, double>{};
    // 预算 = 宽度 − 序号 44 − 「⋯」40 − 标题约 300（含封面）− 时长 64，再放宽 140；
    // 每个可选列依次按记住的宽度（默认 140）加间距 16 占用预算，放不下的列不显示。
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
    return DesktopTrackColumns(
      artist: artist,
      album: album,
      time: showTime,
      fileName: fileName,
      table: table,
      widths: widths,
      order: _currentOrder(),
    );
  }

  /// 列 [f] 是否显示。
  bool shows(DesktopTrackField f) => switch (f) {
        DesktopTrackField.title => true,
        DesktopTrackField.artist => artist,
        DesktopTrackField.album => album,
        DesktopTrackField.fileName => fileName,
        DesktopTrackField.time => time,
      };

  /// 显示中的全部列（含标题与时长），从左到右。
  List<DesktopTrackField> get visible => [for (final f in order) if (shows(f)) f];

  /// 显示中的可选列（歌手、专辑、文件名），从左到右。
  List<DesktopTrackField> get optional =>
      [for (final f in visible) if (f != DesktopTrackField.title && f != DesktopTrackField.time) f];
}

/// 给定总宽度下一行各列的实际宽度；表头与每一行共用，保证各列对齐。
class DesktopTrackGeometry {
  /// 标题列宽度：占用其他列分完后剩下的空间。
  final double title;

  /// 显示中的可选列宽度。
  final Map<DesktopTrackField, double> widths;
  final bool time;

  /// 显示中的全部列，从左到右。
  final List<DesktopTrackField> order;
  const DesktopTrackGeometry({required this.title, required this.widths, required this.time, required this.order});

  /// 列 [f] 的宽度；隐藏的可选列为 0。
  double widthOf(DesktopTrackField f) => switch (f) {
        DesktopTrackField.title => title,
        DesktopTrackField.time => _timeWidth,
        _ => widths[f] ?? 0,
      };

  /// 相邻两列之间是否留间距：时长列靠自身对齐方式留白，与相邻列之间不再加间距（因此列宽合计与列的顺序无关）。
  static bool gapBetween(DesktopTrackField? a, DesktopTrackField b) =>
      a != null && a != DesktopTrackField.time && b != DesktopTrackField.time;

  /// [field] 列的左边缘（相对行的左边）；第一列从序号与封面之后开始。
  double startOf(DesktopTrackField field) {
    var x = _indexWidth + _artworkWidth;
    DesktopTrackField? prev;
    for (final f in order) {
      if (gapBetween(prev, f)) x += _columnGap;
      if (f == field) return x;
      x += widthOf(f);
      prev = f;
    }
    return x;
  }

  /// 可拖动调整宽度的列边界：相邻且中间留有间距的两列（即不含时长列的相邻列对）。
  List<(DesktopTrackField, DesktopTrackField)> get resizableEdges => [
        for (var i = 1; i < order.length; i++)
          if (gapBetween(order[i - 1], order[i])) (order[i - 1], order[i]),
      ];

  /// 按总宽度 [width] 分配：拖过的列用记住的宽度，其余可选列按「标题 5 : 其余各 3」的比例分配；
  /// 标题列占剩下的空间且不少于最小宽度——不够时按各列超出最小宽度的富余部分等比收窄，仍不够再整体等比缩小，保证不溢出。
  factory DesktopTrackGeometry.of(double width, DesktopTrackColumns columns) {
    final fields = columns.optional;
    final avail = width - _indexWidth - _artworkWidth - (columns.time ? _timeWidth : 0) - _trailingWidth - _columnGap * fields.length;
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
    return DesktopTrackGeometry(title: title < 0 ? 0 : title, widths: widths, time: columns.time, order: columns.visible);
  }
}

/// 表格的排序：只改变显示顺序，不改动歌单本身。
class DesktopTrackSort {
  final DesktopTrackField field;
  final bool descending;
  const DesktopTrackSort(this.field, {this.descending = false});

  /// 点表头后的新排序：换一列时按该列升序，再点同一列在升序 / 降序之间切换（与 Finder、音乐 App 一致）。
  /// 恢复原顺序改由表头右键菜单的「默认顺序」完成。
  static DesktopTrackSort next(DesktopTrackSort? current, DesktopTrackField field) {
    if (current == null || current.field != field) return DesktopTrackSort(field);
    return DesktopTrackSort(field, descending: !current.descending);
  }

  @override
  bool operator ==(Object other) => other is DesktopTrackSort && other.field == field && other.descending == descending;
  @override
  int get hashCode => Object.hash(field, descending);
}

/// 歌曲的文件名：本地歌曲取文件路径的最后一段，网盘歌曲取网盘中的文件名；在线歌曲没有文件名，返回空串。
String desktopTrackFileName(Map item) {
  final meta = item['meta'] is Map ? item['meta'] as Map : const {};
  final path = meta['filePath'];
  if (path is String && path.isNotEmpty) return path.split(RegExp(r'[\\/]')).last;
  final cloud = meta['cloud'];
  if (cloud is Map && cloud['name'] is String) return cloud['name'] as String;
  return '';
}

/// 把 `mm:ss` / `h:mm:ss` 形式的时长转成秒；没有时长时返回 -1。
int _seconds(dynamic interval) {
  if (interval is! String || interval.isEmpty) return -1;
  var total = 0;
  for (final part in interval.split(':')) {
    total = total * 60 + (int.tryParse(part.trim()) ?? 0);
  }
  return total;
}

/// 文字列排序用的键：去空白、转小写。
String _sortText(Map item, DesktopTrackField f) => switch (f) {
      DesktopTrackField.title => item['name']?.toString() ?? '',
      DesktopTrackField.artist => item['singer']?.toString() ?? '',
      DesktopTrackField.album => (item['meta'] is Map ? (item['meta'] as Map)['albumName']?.toString() : null) ?? '',
      DesktopTrackField.fileName => desktopTrackFileName(item),
      DesktopTrackField.time => '',
    }
        .trim()
        .toLowerCase();

/// 按 [sort] 计算显示顺序，返回原列表的下标。空值总排在最后（与升降序无关），值相同时保持原顺序；[sort] 为 null 时保持原顺序。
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

/// 包住表头和行：列显示、列宽、列顺序相关的设置或拖动中的临时值变化时重建。
class DesktopTrackColumnsBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  const DesktopTrackColumnsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    // 逐个嵌套监听：歌手 / 专辑列、显示时长、显示文件名、列宽、列顺序这几项设置，最内层再监听拖动中的临时值。
    Widget watch(List<String> keys) => keys.isEmpty
        ? ValueListenableBuilder<Object?>(
            valueListenable: _liveOrder,
            builder: (context, _, _) => ValueListenableBuilder<Object?>(
              valueListenable: _liveWidths,
              builder: (context, _, _) => Builder(builder: builder),
            ),
          )
        : SettingValueBuilder<dynamic>(settingKey: keys.first, builder: (context, _) => watch(keys.sublist(1)));
    return watch(const [
      desktopTrackColumnsKey,
      'list.isShowInterval',
      showFileNameSettingKey,
      desktopTrackColumnWidthsKey,
      desktopTrackColumnOrderKey,
    ]);
  }
}

/// 表头右键菜单中「默认顺序」项的 id（其余项的 id 是列本身）。
const _defaultOrderId = '_defaultOrder';

/// 表头菜单中「恢复默认列顺序」项的 id。
const _defaultColumnOrderId = '_defaultColumnOrder';

/// 表头菜单（右键表头或点表头右端的按钮）：选择显示哪些列，时长列与文件名列分别写回「显示时长」「显示文件名」设置；
/// 也可恢复默认列顺序。给了 [onDefaultOrder] 时多一项「默认顺序」（[sorted] 为 false 时不可用）：
/// 点表头只在升序 / 降序之间切换，回到原顺序要走这里（相当于 Finder、音乐 App 的「排序方式 › 无」）。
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
      // 列顺序靠在表头拖动列名调整（组标题即为提示）；这里只放「恢复默认」，已是默认顺序时不可用。
      IosMenuSection(title: i18n.t('desktop_columns_order_hint'), [
        IosMenuItem<Object>(
          _defaultColumnOrderId,
          i18n.t('desktop_columns_default_order'),
          disabled: listEquals(_currentOrder(), desktopTrackDefaultOrder),
        ),
      ]),
    ],
  );
  if (picked == _defaultOrderId) {
    onDefaultOrder?.call();
    return;
  }
  if (picked == _defaultColumnOrderId) {
    updateSetting({desktopTrackColumnOrderKey: ''});
    return;
  }
  if (picked is! DesktopTrackField || picked == DesktopTrackField.title) return;
  if (picked == DesktopTrackField.time) {
    updateSetting({'list.isShowInterval': !showTime});
    return;
  }
  if (picked == DesktopTrackField.fileName) {
    updateSetting({showFileNameSettingKey: !chosen.contains(DesktopTrackField.fileName)});
    return;
  }
  final next = {...chosen};
  if (!next.remove(picked)) next.add(picked);
  updateSetting({
    desktopTrackColumnsKey: [for (final f in const [DesktopTrackField.artist, DesktopTrackField.album]) if (next.contains(f)) f.name].join(','),
  });
}

/// 桌面专用字号（桌面 pt，不走手机 → 桌面换算）：合并进 MuseloText 的 style，覆盖它按手机字号算出的大小。
TextStyle _desktopText(double pt, [TextStyle? extra]) => TextStyle(fontSize: setDesktopSpText(pt)).merge(extra);

/// 歌曲表格一行的列布局：表头与每一行共用 [DesktopTrackGeometry]，保证各列对齐（lists-and-tables.md › macOS）。
class _TrackLayout extends StatelessWidget {
  final DesktopTrackColumns columns;
  final Widget index;

  /// 紧跟序号的封面格（表头中为空）。
  final Widget? artwork;
  final Widget title;
  final Widget? artist;
  final Widget? album;
  final Widget? fileName;
  final Widget? time;
  final Widget trailing;

  /// 叠加在行上的内容，表头用它在列之间画可拖动的分隔线。
  final Widget Function(DesktopTrackGeometry geometry)? overlay;
  const _TrackLayout({
    required this.columns,
    required this.index,
    this.artwork,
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
        Widget cell(DesktopTrackField f) {
          final child = switch (f) {
            DesktopTrackField.title => title,
            DesktopTrackField.artist => artist,
            DesktopTrackField.album => album,
            DesktopTrackField.fileName => fileName,
            DesktopTrackField.time => Align(
                // 时长数字贴近相邻列：位于最后时靠右，位于最前时靠左，夹在中间时居中。
                alignment: g.order.last == f
                    ? AlignmentDirectional.centerEnd
                    : g.order.first == f
                        ? AlignmentDirectional.centerStart
                        : Alignment.center,
                child: time,
              ),
          };
          // 按列给 key：拖动表头换列顺序时，正在拖的那一格保持同一个 State，手势不会中断。
          return SizedBox(key: ValueKey(f), width: g.widthOf(f), child: child ?? const SizedBox());
        }
        final children = <Widget>[
          SizedBox(width: _indexWidth, child: Center(child: index)),
          SizedBox(
            width: _artworkWidth,
            child: Align(alignment: AlignmentDirectional.centerStart, child: artwork ?? const SizedBox()),
          ),
        ];
        DesktopTrackField? prev;
        for (final f in g.order) {
          if (DesktopTrackGeometry.gapBetween(prev, f)) children.add(SizedBox(key: ValueKey('gap_${f.name}'), width: _columnGap));
          children.add(cell(f));
          prev = f;
        }
        children.add(SizedBox(width: _trailingWidth, child: Center(child: trailing)));
        final row = Row(children: children);
        final over = overlay;
        if (over == null) return row;
        return Stack(fit: StackFit.expand, children: [row, over(g)]);
      });
}

/// 表头：#、标题、歌手、专辑、文件名、时长。列名用名词短语、不加标点（lists-and-tables.md › Best practices）。
/// 给了 [onSort] 时点列名排序（升序 ⇄ 降序），当前排序列显示箭头；右键表头或点右端的按钮选择显示的列，
/// 右键菜单中的「默认顺序」恢复原顺序。列名可左右拖动调整顺序；列之间的分隔线可拖动调整列宽（双击恢复按比例分配）。
class DesktopTrackHeader extends StatefulWidget {
  final DesktopTrackColumns columns;
  final bool rank;
  final DesktopTrackSort? sort;
  /// 点列名时回调新的排序；传 null 表示恢复原顺序。为 null 时表头不可排序。
  final ValueChanged<DesktopTrackSort?>? onSort;

  /// 这张表的数据是否有时长（部分在线列表没有），决定菜单里是否出现时长列。
  final bool timeAvailable;
  const DesktopTrackHeader({super.key, required this.columns, this.rank = false, this.sort, this.onSort, this.timeAvailable = true});

  @override
  State<DesktopTrackHeader> createState() => _DesktopTrackHeaderState();
}

class _DesktopTrackHeaderState extends State<DesktopTrackHeader> {
  /// 最近一次布局的列几何，拖动开始时取用。
  DesktopTrackGeometry? _geometry;

  /// 正在拖动换位的列，以及按下时的几何、全部列顺序与累计位移。
  DesktopTrackField? _dragging;
  DesktopTrackGeometry? _dragGeometry;
  List<DesktopTrackField> _dragOrder = const [];
  double _dx = 0;

  void _onDragStart(DesktopTrackField field) {
    final g = _geometry;
    if (g == null || g.order.length < 2) return;
    _dragGeometry = g;
    _dragOrder = widget.columns.order;
    _dx = 0;
    setState(() => _dragging = field);
  }

  /// 拖着列名左右移动：列名中心越过哪些列的中心，就排到它们后面（与按下时的位置比较）；
  /// 顺序随拖随变（写入临时顺序），表格各行同步换列。
  void _onDragUpdate(DragUpdateDetails d) {
    final field = _dragging;
    final g = _dragGeometry;
    if (field == null || g == null) return;
    _dx += Directionality.of(context) == TextDirection.rtl ? -d.delta.dx : d.delta.dx;
    double center(DesktopTrackField f) => g.startOf(f) + g.widthOf(f) / 2;
    final c = center(field) + _dx;
    final index = [for (final f in g.order) if (f != field && center(f) < c) f].length;
    final next = moveDesktopTrackColumn(_dragOrder, g.order, field, index);
    if (!listEquals(next, _liveOrder.value ?? _dragOrder)) _liveOrder.value = next;
  }

  void _onDragEnd() {
    final live = _liveOrder.value;
    if (live != null) updateSetting({desktopTrackColumnOrderKey: serializeDesktopTrackColumnOrder(live)});
    _liveOrder.value = null;
    _dragGeometry = null;
    if (mounted) setState(() => _dragging = null);
  }

  @override
  void dispose() {
    if (_dragging != null) _liveOrder.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tokens = theme.tokens;
    final sort = widget.sort;
    final columns = widget.columns;
    // 整格可点可拖：点列名排序（升序 ⇄ 降序），左右拖动调整列的位置；拖动中的列垫浅底。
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
      final onSort = widget.onSort;
      final dragging = _dragging == field;
      // 表头不是链接，保持箭头指针（手形只用于链接）；拖动中显示抓取形状。
      Widget result = MouseRegion(
        cursor: dragging ? SystemMouseCursors.grabbing : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSort == null ? null : () => onSort(DesktopTrackSort.next(sort, field)),
          onHorizontalDragStart: (_) => _onDragStart(field),
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: (_) => _onDragEnd(),
          onHorizontalDragCancel: _onDragEnd,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            decoration: dragging ? BoxDecoration(color: tokens.fill, borderRadius: BorderRadius.circular(4)) : null,
            child: Align(alignment: align, child: content),
          ),
        ),
      );
      if (onSort != null) {
        result = DesktopTooltip(
          message: context.t('desktop_sort_by', {'name': _fieldLabel(field)}),
          child: Semantics(button: true, child: result),
        );
      }
      return result;
    }

    final onSort = widget.onSort;
    void openMenu(Rect anchor) => showDesktopTrackColumnsMenu(
          context,
          anchor,
          timeAvailable: widget.timeAvailable,
          sorted: sort != null,
          onDefaultOrder: onSort == null ? null : () => onSort(null),
        );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => openMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
      child: Container(
        height: desktopTrackHeaderHeight,
        // 与行同宽（DesktopTrackRow 两侧各留 desktopTableInset - 8），表头各列才能与行的各列逐像素对齐。
        margin: const EdgeInsets.symmetric(horizontal: desktopTableInset - 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
        child: _TrackLayout(
          columns: columns,
          index: MuseloText('#', fontWeight: MuseloType.semibold, color: tokens.labelSecondary, numberOfLines: 1, style: _desktopText(11)),
          title: cell(DesktopTrackField.title),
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
          overlay: (g) {
            _geometry = g;
            return Stack(children: [
              for (final (left, right) in g.resizableEdges)
                PositionedDirectional(
                  start: g.startOf(right) - _columnGap / 2 - _ColumnDivider.hitWidth / 2,
                  top: 0,
                  bottom: 0,
                  width: _ColumnDivider.hitWidth,
                  child: _ColumnDivider(columns: columns, geometry: g, left: left, right: right),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

/// 表头中相邻两列之间的分隔线：左右拖动挪动两列的边界（左列变宽、右列变窄，其他列不动；
/// 其中一边是标题列时由标题列吸收变化），两列都不小于最小宽度；松手后按表格类型记住列宽。
/// 双击恢复按比例分配。指针为「调整列宽」形状。
class _ColumnDivider extends StatefulWidget {
  final DesktopTrackColumns columns;
  final DesktopTrackGeometry geometry;
  final DesktopTrackField left;
  final DesktopTrackField right;
  const _ColumnDivider({required this.columns, required this.geometry, required this.left, required this.right});

  /// 分隔线的命中宽度（逻辑像素）。
  static const double hitWidth = 9;

  @override
  State<_ColumnDivider> createState() => _ColumnDividerState();
}

class _ColumnDividerState extends State<_ColumnDivider> {
  bool _hover = false;
  bool _dragging = false;

  /// 按下时的各列宽度（按比例分配的列也在此刻定成像素宽度）与标题列宽度。
  Map<DesktopTrackField, double> _start = const {};
  double _startTitle = 0;
  double _dx = 0;

  void _onStart(DragStartDetails _) {
    _start = Map.of(widget.geometry.widths);
    _startTitle = widget.geometry.title;
    _dx = 0;
    setState(() => _dragging = true);
  }

  void _onUpdate(DragUpdateDetails d) {
    // 从右到左的语言中列从右往左排，拖动方向要反过来。
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _dx += rtl ? -d.delta.dx : d.delta.dx;
    const title = DesktopTrackField.title;
    final right = widget.right;
    final left = widget.left;
    double width(DesktopTrackField f) => f == title ? _startTitle : _start[f]!;
    double min(DesktopTrackField f) => f == title ? _minTitleWidth : _minWidths[f]!;
    final rightW = width(right);
    final leftW = width(left);
    final maxDx = rightW - min(right);
    final minDx = -(leftW - min(left));
    final dx = maxDx < minDx ? 0.0 : _dx.clamp(minDx, maxDx);
    final table = widget.columns.table;
    final all = {..._allWidths()};
    final widths = all[table] = {...?all[table], ..._start};
    // 标题列不记宽度：它占剩下的空间，另一边改了它自然跟着变。
    if (right != title) widths[right] = rightW - dx;
    if (left != title) widths[left] = leftW + dx;
    _liveWidths.value = all;
  }

  void _commit() {
    final live = _liveWidths.value;
    if (live != null) updateSetting({desktopTrackColumnWidthsKey: serializeDesktopTrackColumnWidths(live)});
    _liveWidths.value = null;
    if (mounted) setState(() => _dragging = false);
  }

  /// 双击：分隔线右侧的列（右侧是标题列时取左侧的列）不再记住宽度，回到按比例分配。
  void _reset() {
    final all = {..._allWidths()};
    final table = widget.columns.table;
    final field = widget.right == DesktopTrackField.title ? widget.left : widget.right;
    final widths = {...?all[table]}..remove(field);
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

/// 一行歌曲：序号（播放中显示喇叭、悬停显示播放键）、封面与歌名、歌手、专辑、文件名、时长、悬停或选中时出现的「⋯」。
/// 交互见 [DesktopSongRow]：单击选中、双击 / 回车播放、右键菜单、⌘/Ctrl / Shift 单击与 Shift + ↑/↓ 高亮多选、⌘A 全选。
class DesktopTrackRow extends StatelessWidget {
  final MusicInfo item;
  final int index;
  final DesktopTrackColumns columns;

  /// 是否正在播放；为 null 时按当前播放歌曲的 id 自动判断（并监听歌曲变化）。
  final bool? active;

  /// 序号列显示的数字，默认 index + 1。表格排序后应传原始位置，名次不随排序变化。
  final int? number;

  /// 排行榜模式：序号即名次，前三名加粗。
  final bool rank;
  final bool showSource;
  /// 音质标签（徽标类型, 文字）。
  final (String?, String)? quality;
  final bool selectMode;
  final bool isSelected;
  /// 为 true 时半透明显示并带悬停说明（当前音乐源都不支持这首歌的平台）。
  final bool dimmed;
  final VoidCallback onActivate;
  final void Function(Rect anchor) onContextMenu;
  final void Function(Rect anchor) onMore;

  /// 勾选模式（[selectMode]）下的修饰键单击；不在勾选模式时修饰键单击只改变高亮选中。
  final void Function(bool range)? onModifierTap;

  /// 表格的显示顺序（排序后的列表），用于 Shift 连选、Shift + ↑/↓ 与 ⌘A / Ctrl+A 全选。
  final List<MusicInfo>? rows;

  /// 右键（或菜单键）所在的行属于多行高亮选中时，菜单作用于整组：收到按显示顺序排列的选中歌曲。
  /// 为 null 时只对这一行弹出 [onContextMenu]。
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
          // 隔行浅底（lists-and-tables.md › macOS：表格可用交替行底色帮助视线横向对齐）。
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
    if (!dimmed) return SizedBox(height: desktopTrackRowHeight, child: row);
    // 当前音乐源都不支持这首歌的平台：半透明显示并悬停说明原因，否则看起来像是坏掉或还在加载。
    return SizedBox(
      height: desktopTrackRowHeight,
      child: DesktopTooltip(
        message: context.t('desktop_song_unsupported_tip'),
        child: Opacity(opacity: 0.5, child: row),
      ),
    );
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
        // 提示文字顺带告诉用户：双击整行或按回车也能播放（单击只是选中）。
        label: context.t('desktop_row_play_hint'),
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
      Expanded(
        child: columns.artist
            ? Row(children: [
                Flexible(child: MuseloText(item['name']?.toString() ?? '', numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null, style: _desktopText(13))),
                const SizedBox(width: 6),
                MuseloOriginBadge(item['source']?.toString()),
                if (badges.isNotEmpty) const SizedBox(width: 6),
                ...badges,
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                MuseloTitleWithOrigin(
                  source: item['source']?.toString(),
                  title: MuseloText(item['name']?.toString() ?? '', numberOfLines: 1, color: main, fontWeight: active ? MuseloType.semibold : null, style: _desktopText(13)),
                ),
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
      artwork: SongArtwork(musicInfo: item, size: 30),
      title: title,
      // 歌手名是链接：点击打开歌手页（悬停变强调色）；点行的其他地方仍是选中 / 双击播放。
      artist: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SingerLink(
          musicInfo: item,
          builder: (context, hover) => MuseloText(singer, numberOfLines: 1, color: hover ? tokens.accent : secondary, style: _desktopText(13)),
        ),
      ),
      // 专辑名也是链接：平台支持专辑且歌曲带专辑 id 时，点击打开专辑页。
      album: Align(
        alignment: AlignmentDirectional.centerStart,
        child: AlbumLink(
          musicInfo: item,
          builder: (context, hover) => MuseloText(album, numberOfLines: 1, color: hover ? tokens.accent : (active ? secondary : tokens.labelSecondary), style: _desktopText(13)),
        ),
      ),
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

/// 各表格的排序，只存在内存中。
final Map<String, DesktopTrackSort> _sorts = {};

/// 表格 [key] 记住的排序：离开页面再回来仍保持；重启应用后恢复原顺序。
DesktopTrackSort? desktopTrackSortOf(String key) => _sorts[key];

/// 设置表格 [key] 的排序；null 表示恢复原顺序。
void setDesktopTrackSort(String key, DesktopTrackSort? sort) {
  if (sort == null) {
    _sorts.remove(key);
  } else {
    _sorts[key] = sort;
  }
}
