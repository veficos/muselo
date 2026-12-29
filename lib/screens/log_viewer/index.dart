import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../components/glass/glass_segmented.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/log.dart' show clearLogs, getLogs, log;
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../../utils/native_modules/file_system.dart' as native_fs;

/// 日志文件中条目之间的分隔行，必须与 utils/log.dart 写日志时使用的分隔符一致。
final _logSplitRxp = RegExp(r'^----muselo log----\n|\n----muselo log----\n|\n----muselo log----$');

/// 单条日志格式为 `<时间> <LOG|WARN|ERROR> <内容>`。时间格式随平台不同，所以以第一个级别关键字为界切分。
final _entryRxp = RegExp(r'^([\s\S]*?) (LOG|WARN|ERROR) ([\s\S]*)$');

enum _Level { error, warn, info }

enum _Filter { all, error, warn, info }

class _Entry {
  const _Entry(this.time, this.level, this.message, this.raw, [this.lines = 1]);
  final String time;
  final _Level level;
  final String message;
  final String raw;

  /// 正文行数（按换行符计）；超过 [_collapsedLines] 时默认折叠。
  final int lines;
}

/// 折叠状态下显示的最大行数。长堆栈完整排版既慢又会占满屏幕，所以默认折叠、点按展开。
const _collapsedLines = 8;

int _lineCount(String text) => '\n'.allMatches(text).length + 1;

class _Parsed {
  const _Parsed(this.entries, this.bytes);
  final List<_Entry> entries;
  final int bytes;
}

/// 解析日志全文并统计 UTF-8 字节数。顶层函数，以便大日志时交给 [compute] 在后台 isolate 执行，避免卡住进场动画。
_Parsed _parseLogs(String text) => _Parsed(_parse(text), utf8.encode(text).length);

List<_Entry> _parse(String text) {
  final entries = <_Entry>[];
  for (final part in text.split(_logSplitRxp)) {
    final raw = part.trim();
    if (raw.isEmpty) continue;
    final m = _entryRxp.firstMatch(raw);
    if (m == null) {
      entries.add(_Entry('', _Level.info, raw, raw, _lineCount(raw)));
      continue;
    }
    final level = switch (m[2]) { 'ERROR' => _Level.error, 'WARN' => _Level.warn, _ => _Level.info };
    final message = m[3]!.trim();
    entries.add(_Entry(m[1]!.trim(), level, message, raw, _lineCount(message)));
  }
  // 文件按时间追加，倒序后最新条目在最上面。
  return entries.reversed.toList();
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// 「查看日志」页：逐条以卡片展示日志，支持按级别筛选、长按复制单条、展开折叠长条目。
/// 底部工具栏可复制全部或保存为文件，导航栏右侧清空日志。
class LogViewer extends StatefulWidget {
  final String componentId;
  const LogViewer({super.key, required this.componentId});
  @override
  State<LogViewer> createState() => _LogViewerState();
}

class _LogViewerState extends State<LogViewer> {
  List<_Entry> _entries = const [];
  int _bytes = 0;
  bool _loading = true;
  bool _saving = false;
  _Filter _filter = _Filter.all;

  /// 缓存的筛选结果，只在日志重新加载或筛选切换时重算，避免每次 build 都过滤。
  List<_Entry> _visible = const [];

  /// 已展开的长条目，按对象身份比较（不同条目内容可能相同）。
  final Set<_Entry> _expanded = Set.identity();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final text = await getLogs();
      // 64K 字符以下直接在主 isolate 解析，省掉 isolate 启动和跨 isolate 拷贝的开销。
      final parsed = text.length < 64 * 1024 ? _parseLogs(text) : await compute(_parseLogs, text);
      if (!mounted) return;
      setState(() {
        _entries = parsed.entries;
        _bytes = parsed.bytes;
        _expanded.clear();
        _visible = _filtered();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pop() => navigations.pop(widget.componentId);

  List<_Entry> _filtered() => switch (_filter) {
        _Filter.all => _entries,
        _Filter.error => _entries.where((e) => e.level == _Level.error).toList(),
        _Filter.warn => _entries.where((e) => e.level == _Level.warn).toList(),
        _Filter.info => _entries.where((e) => e.level == _Level.info).toList(),
      };

  /// 复制或导出用的全文：顺序与页面一致（最新在前），条目之间空一行。
  String get _fullText => _entries.map((e) => e.raw).join('\n\n');

  Future<void> _copyAll() async {
    if (_entries.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _fullText));
    toast(i18n.t('log_viewer_copied', {'count': _entries.length}));
  }

  Future<void> _copyEntry(_Entry e) async {
    await Clipboard.setData(ClipboardData(text: e.raw));
    toast(i18n.t('copy_name_tip'));
  }

  Future<void> _download() async {
    if (_entries.isEmpty || _saving) return;
    setState(() => _saving = true);
    final d = DateTime.now();
    final name = 'muselo-log-${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}${_two(d.second)}.log';
    try {
      // Android 走原生 createDocument（系统保存位置选择器）；其他平台用 file_picker，iOS 上即「存储到文件」。
      final bytes = Uint8List.fromList(utf8.encode(_fullText));
      final path = Platform.isAndroid
          ? await native_fs.createDocument(name, 'text/plain', bytes)
          : await FilePicker.platform.saveFile(
              dialogTitle: i18n.t('log_viewer_download'),
              fileName: name,
              bytes: bytes,
            );
      if (path != null) toast(i18n.t('log_viewer_saved', {'name': name}));
    } catch (e) {
      // 原始异常只写日志；界面弹出可重试的失败提示。重试前先复位 _saving，否则 _download 会直接返回。
      log.error('save log file failed: $e');
      if (mounted) setState(() => _saving = false);
      await showFailureAlert(i18n.t('log_viewer_save_failed'), message: i18n.t('log_viewer_save_failed_tip'), onRetry: _download);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    if (_entries.isEmpty) return;
    final r = await showIosAlert(
      context: context,
      title: i18n.t('log_viewer_clear_title'),
      message: i18n.t('log_viewer_clear_message'),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('setting_other_log_btn_clean'), destructive: true),
      ],
    );
    if (r != 1) return;
    await clearLogs();
    // 重新加载后列表就地变为空状态，无需额外提示。
    await _load();
  }

  String _filterLabel(_Filter f) => switch (f) {
        _Filter.all => i18n.t('log_viewer_filter_all'),
        _Filter.error => i18n.t('log_viewer_level_error'),
        _Filter.warn => i18n.t('log_viewer_level_warn'),
        _Filter.info => i18n.t('log_viewer_level_info'),
      };

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final visible = _visible;
    final monoStyle = TextStyle(
      fontFamily: Platform.isIOS ? 'Menlo' : 'monospace',
      fontSize: setSpText(IosType.ptFootnote),
      height: 1.4,
      color: IosColors.label(theme),
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final toolbarH = scaleSizeH(56);
    return PageContent(
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          IosNavBar(
            title: i18n.t('log_viewer_title'),
            onBack: _pop,
            trailing: IosBarTextButton(i18n.t('setting_other_log_btn_clean'), destructive: true, onPress: _entries.isEmpty ? null : _clear),
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, scaleSizeH(4), IosMetrics.groupInset, scaleSizeH(8)),
            child: GlassSegmented<_Filter>(
              values: _Filter.values,
              selected: _filter,
              labelOf: _filterLabel,
              expand: true,
              onChanged: (f) {
                setState(() {
                  _filter = f;
                  _visible = _filtered();
                });
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const IosLoadingView()
                : visible.isEmpty
                    ? IosEmptyState(
                        icon: CupertinoIcons.doc_text_search,
                        title: _entries.isEmpty ? i18n.t('setting_other_log_tip_null') : i18n.t('log_viewer_filter_empty'),
                      )
                    : ListView.builder(
                        // 条目高度差异大，多预建一些屏外内容，减少快速滑动时的空白帧。
                        scrollCacheExtent: ScrollCacheExtent.pixels(scaleSizeH(600)),
                        padding: EdgeInsets.only(top: scaleSizeH(4), bottom: toolbarH + bottomInset + scaleSizeH(28)),
                        itemCount: visible.length + 1,
                        itemBuilder: (context, i) {
                          if (i == 0) {
                            return Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + IosMetrics.rowInset, 0, IosMetrics.groupInset, scaleSizeH(6)),
                              child: MuseloText(
                                i18n.t('log_viewer_summary', {'count': visible.length, 'size': _formatSize(_bytes)}),
                                size: IosType.ptFootnote,
                                color: IosColors.secondaryLabel(theme),
                              ),
                            );
                          }
                          final e = visible[i - 1];
                          final collapsible = e.lines > _collapsedLines;
                          return _EntryCard(
                            key: ObjectKey(e),
                            entry: e,
                            monoStyle: monoStyle,
                            expanded: !collapsible || _expanded.contains(e),
                            onTap: collapsible
                                ? () {
                                    setState(() => _expanded.contains(e) ? _expanded.remove(e) : _expanded.add(e));
                                  }
                                : null,
                            onLongPress: () => _copyEntry(e),
                          );
                        },
                      ),
          ),
        ]),
        Positioned(
          left: IosMetrics.groupInset,
          right: IosMetrics.groupInset,
          bottom: bottomInset + scaleSizeH(10),
          height: toolbarH,
          child: _Toolbar(
            enabled: _entries.isNotEmpty,
            saving: _saving,
            onCopy: _copyAll,
            onDownload: _download,
          ),
        ),
      ]),
    );
  }
}

/// 单条日志卡片：级别、时间与等宽正文，可折叠的条目底部显示展开 / 收起提示。
/// 正文用普通 [Text] 同步排版且不可选中（改为长按复制整条）：原生文本视图要逐条异步测量和栅格化，
/// 长日志列表滑动时会掉帧。
class _EntryCard extends StatelessWidget {
  const _EntryCard({super.key, required this.entry, required this.monoStyle, required this.expanded, required this.onLongPress, this.onTap});
  final _Entry entry;
  final TextStyle monoStyle;
  final bool expanded;
  final VoidCallback onLongPress;

  /// 非 null 表示该条目可折叠，点按切换展开 / 收起。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final (color, label, icon) = switch (entry.level) {
      _Level.error => (IosColors.destructive(theme), i18n.t('log_viewer_level_error'), CupertinoIcons.xmark_octagon_fill),
      _Level.warn => (theme.tokens.warning, i18n.t('log_viewer_level_warn'), CupertinoIcons.exclamationmark_triangle_fill),
      _Level.info => (IosColors.secondaryLabel(theme), i18n.t('log_viewer_level_info'), CupertinoIcons.info_circle_fill),
    };
    final caption = TextStyle(fontSize: setSpText(IosType.ptCaption1), color: IosColors.secondaryLabel(theme));
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, 0, IosMetrics.groupInset, scaleSizeH(10)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress, // PC 上右键等同长按：复制整条。
        // 刻意不用 IosCard：它的超椭圆裁剪、渐变描边和模糊投影在大量高卡片上逐帧重绘，是滑动掉帧的主因。
        // 这里只画同色圆角底和细描边，外观接近而绘制成本低得多。
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: MuseloGlass.fill(theme, IosCard.tintAmount),
            borderRadius: BorderRadius.circular(IosMetrics.groupRadius),
            border: Border.all(color: IosColors.separator(theme), width: IosMetrics.hairline(context)),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(10), IosMetrics.rowInset, scaleSizeH(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(icon, size: scaleSizeW(14), color: color),
                    SizedBox(width: scaleSizeW(5)),
                    Text(
                      label,
                      style: caption.copyWith(color: color, fontWeight: IosType.semibold),
                    ),
                    SizedBox(width: scaleSizeW(8)),
                    Expanded(
                      child: Text(entry.time, style: caption, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end),
                    ),
                  ],
                ),
                SizedBox(height: scaleSizeH(6)),
                Text(entry.message, style: monoStyle, maxLines: expanded ? null : _collapsedLines, overflow: expanded ? null : TextOverflow.ellipsis),
                if (onTap != null) ...[
                  SizedBox(height: scaleSizeH(6)),
                  Row(
                    children: [
                      Icon(expanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: scaleSizeW(12), color: IosColors.tint(theme)),
                      SizedBox(width: scaleSizeW(4)),
                      Text(
                        expanded ? '${entry.lines}' : '$_collapsedLines/${entry.lines}',
                        style: caption.copyWith(color: IosColors.tint(theme), fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部浮动玻璃工具栏：复制全部、保存为文件（保存中显示菊花并禁止重复点击）。
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.enabled, required this.saving, required this.onCopy, required this.onDownload});
  final bool enabled;
  final bool saving;
  final VoidCallback onCopy;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final h = scaleSizeH(56);
    Widget button(IconData icon, String label, VoidCallback onTap, {bool busy = false}) {
      final fg = enabled ? IosColors.tint(theme) : IosColors.tertiaryLabel(theme);
      return Expanded(
        child: Semantics(
          button: true,
          enabled: enabled,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled && !busy ? onTap : null,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              busy
                  ? CupertinoActivityIndicator(radius: scaleSizeW(9), color: fg)
                  : Icon(icon, size: scaleSizeW(20), color: fg),
              SizedBox(width: scaleSizeW(7)),
              MuseloText(label, size: IosType.ptSubhead, fontWeight: IosType.semibold, color: fg),
            ]),
          ),
        ),
      );
    }

    return GlassLayer(
      tintAmount: 0.62,
      child: GlassSurface(
        grouped: true,
        radius: h / 2,
        child: SizedBox(
          height: h,
          child: Row(children: [
            button(CupertinoIcons.doc_on_doc, i18n.t('log_viewer_copy'), onCopy),
            Container(width: IosMetrics.hairline(context), height: h * 0.45, color: IosColors.separator(theme)),
            button(CupertinoIcons.arrow_down_doc, i18n.t('log_viewer_download'), onDownload, busy: saving),
          ]),
        ),
      ),
    );
  }
}
