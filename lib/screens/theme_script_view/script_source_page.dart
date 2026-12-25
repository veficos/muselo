import 'dart:convert' show utf8;
import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import 'highlight.dart';

/// 超过此长度（字符数）的脚本放到后台 isolate 着色，避免进入页面时卡顿。
const _backgroundAbove = 32 * 1024;

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// 要展示的脚本：标题、源码，以及摘要行末尾的附加标签（版本、来源等）。
class ScriptSource {
  final String name;
  final String script;
  final List<String> tags;
  const ScriptSource({required this.name, required this.script, this.tags = const []});
}

/// 通用的脚本源码查看页（主题、均衡器、自定义源脚本共用）：只读展示源码，带行号与语法着色。
/// 右上角复制全文，长按某行复制该行。[load] 返回 null 或抛出异常时显示 [notFoundText]。
class ScriptSourcePage extends StatefulWidget {
  final String componentId;
  final Future<ScriptSource?> Function() load;
  final String notFoundText;
  const ScriptSourcePage({super.key, required this.componentId, required this.load, required this.notFoundText});

  @override
  State<ScriptSourcePage> createState() => _ScriptSourcePageState();
}

class _ScriptSourcePageState extends State<ScriptSourcePage> {
  ScriptSource? _script;
  List<List<JsRun>>? _lines;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    ScriptSource? s;
    try {
      s = await widget.load();
    } catch (_) {
      s = null;
    }
    List<List<JsRun>>? lines;
    if (s != null) {
      lines = s.script.length > _backgroundAbove ? await compute(highlightJs, s.script) : highlightJs(s.script);
    }
    if (!mounted) return;
    setState(() {
      _script = s;
      _lines = lines;
      _loading = false;
    });
  }

  void _pop() => navigations.pop(widget.componentId);

  Future<void> _copyAll() async {
    final s = _script;
    if (s == null) return;
    await Clipboard.setData(ClipboardData(text: s.script));
    toast(i18n.t('theme_script_copied'));
  }

  Future<void> _copyLine(int index) async {
    final s = _script;
    if (s == null) return;
    final all = s.script.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    if (index >= all.length) return;
    await Clipboard.setData(ClipboardData(text: all[index]));
    toast(i18n.t('theme_script_line_copied', {'line': index + 1}));
  }

  @override
  Widget build(BuildContext context) {
    final s = _script;
    final lines = _lines;
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(
            title: s?.name ?? '',
            onBack: _pop,
            trailing: s == null ? null : IosBarIconButton(icon: CupertinoIcons.doc_on_doc, semanticLabel: context.t('theme_script_copy'), onPress: _copyAll),
          ),
          Expanded(
            child: _loading
                ? const IosLoadingView()
                : s == null || lines == null
                    ? IosEmptyState(icon: CupertinoIcons.doc_text, title: widget.notFoundText)
                    : _CodeView(script: s, lines: lines, onLongPressLine: _copyLine),
          ),
        ],
      ),
    );
  }
}

/// 代码区：顶部是行数、大小与标签摘要，下面是按行懒加载的带行号代码列表。
class _CodeView extends StatelessWidget {
  const _CodeView({required this.script, required this.lines, required this.onLongPressLine});
  final ScriptSource script;
  final List<List<JsRun>> lines;
  final ValueChanged<int> onLongPressLine;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final t = theme.tokens;
    final mono = TextStyle(
      fontFamily: Platform.isIOS ? 'Menlo' : 'monospace',
      fontSize: setSpText(IosType.ptFootnote) * 0.92,
      height: 1.45,
      color: IosColors.label(theme),
    );
    final styles = <int, TextStyle?>{
      JsTok.plain: null,
      JsTok.comment: TextStyle(color: t.labelTertiary, fontStyle: FontStyle.italic),
      JsTok.string: TextStyle(color: t.success),
      JsTok.number: TextStyle(color: t.warning),
      JsTok.keyword: TextStyle(color: t.accent, fontWeight: IosType.semibold),
      JsTok.literal: TextStyle(color: t.warning),
      JsTok.truncated: TextStyle(color: t.labelSecondary, fontStyle: FontStyle.italic),
    };
    final gutterStyle = mono.copyWith(color: t.labelTertiary);
    final digits = lines.length.toString().length;
    // 行号栏按最大行号的位数定宽；等宽字体每个数字约 0.6em 宽。
    final gutterW = mono.fontSize! * 0.62 * digits + scaleSizeW(10);
    final bytes = utf8.encode(script.script).length;
    final info = [
      context.t('theme_script_summary', {'lines': lines.length, 'size': _formatSize(bytes)}),
      ...script.tags.where((t) => t.isNotEmpty),
    ].join(' · ');
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + IosMetrics.rowInset, scaleSizeH(4), IosMetrics.groupInset, scaleSizeH(8)),
          child: MuseloText(info, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, 0, IosMetrics.groupInset, bottomInset + scaleSizeH(12)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: MuseloGlass.fill(theme, IosCard.tintAmount),
                borderRadius: BorderRadius.circular(IosMetrics.groupRadius),
                border: Border.all(color: IosColors.separator(theme), width: IosMetrics.hairline(context)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(IosMetrics.groupRadius),
                child: ListView.builder(
                  scrollCacheExtent: ScrollCacheExtent.pixels(scaleSizeH(600)),
                  padding: EdgeInsets.symmetric(vertical: scaleSizeH(10)),
                  itemCount: lines.length,
                  itemBuilder: (context, i) {
                    final runs = lines[i];
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => onLongPressLine(i),
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(end: scaleSizeW(12)),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: gutterW,
                              child: Text('${i + 1}', style: gutterStyle, textAlign: TextAlign.right, maxLines: 1),
                            ),
                            SizedBox(width: scaleSizeW(10)),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: mono,
                                  children: [
                                    for (final (text, kind) in runs) TextSpan(text: text, style: styles[kind]),
                                  ],
                                ),
                                // 强制行高，空行也占满一行高度。
                                strutStyle: StrutStyle.fromTextStyle(mono, forceStrutHeight: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
