import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../common/button.dart';
import '../common/rich_text.dart';
import '../common/text.dart';
import '../ios/ios_list.dart';
import '../ios/ios_nav_bar.dart';
import '../ios/ios_theme.dart';
import '../page_content.dart';
import 'doc_model.dart';
import '../../theme/color_parser.dart';

export 'doc_model.dart';

// 代码与 API 名称用的等宽字体。
final String _mono = Platform.isIOS ? 'Menlo' : 'monospace';

// 正文字号与行高倍数（pt）。中文长段落用 1.6 倍左右的行距更易读。
double get _ptBody => IosType.ptCallout;
const double _bodyHeight = 1.62;

/// 说明文档页：页首、目录、按节排版的正文与页脚。
///
/// 正文支持段落、行内代码、带高亮 / 换行 / 复制的代码块、定义列表、事件卡片与提示框；点目录可跳到各节。
class DocPage extends StatefulWidget {
  final DocContent content;
  final VoidCallback onBack;
  const DocPage({super.key, required this.content, required this.onBack});

  @override
  State<DocPage> createState() => _DocPageState();
}

class _DocPageState extends State<DocPage> {
  final _scroll = ScrollController();
  late final _keys = {for (final s in widget.content.sections) s.id: GlobalKey()};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jump(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx, duration: IosMotion.page, curve: IosMotion.pageCurve);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.content;
    final pad = EdgeInsets.symmetric(horizontal: IosMetrics.groupInset);
    return _DocScope(
      dimPrefix: c.dimPrefix,
      child: PageContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IosNavBar(title: c.title, onBack: widget.onBack),
            Expanded(
              // 内容固定且不长，整页一次构建，目录跳转才能拿到每节的位置。
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.only(top: scaleSizeH(4), bottom: scaleSizeH(40)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Hero(content: c),
                    if (c.introLead > 0)
                      Padding(padding: pad, child: _Blocks(c.intro.take(c.introLead).toList())),
                    SizedBox(height: MuseloSpace.lg),
                    _Toc(sections: c.sections, onTap: _jump),
                    Padding(padding: pad, child: _Blocks(c.intro.skip(c.introLead).toList())),
                    for (final (i, s) in c.sections.indexed)
                      Padding(
                        key: _keys[s.id],
                        padding: pad.copyWith(top: MuseloSpace.xxl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SectionTitle(index: i + 1, section: s),
                            SizedBox(height: MuseloSpace.md),
                            _Blocks(s.blocks),
                          ],
                        ),
                      ),
                    SizedBox(height: MuseloSpace.xxl),
                    if (c.footer != null || c.footerUrl != null) _Footer(content: c),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 把文档级设置（定义项的弱化前缀）传给下层组件。
class _DocScope extends InheritedWidget {
  final String? dimPrefix;
  const _DocScope({required this.dimPrefix, required super.child});
  static String? prefixOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_DocScope>()?.dimPrefix;
  @override
  bool updateShouldNotify(_DocScope old) => old.dimPrefix != dimPrefix;
}

// 页首：图标、标题、一句话用途和几个关键约束标签。
class _Hero extends StatelessWidget {
  final DocContent content;
  const _Hero({required this.content});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final icon = scaleSizeW(64);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.sm, IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.xl),
      child: Column(children: [
        Container(
          width: icon,
          height: icon,
          decoration: ShapeDecoration(
            color: theme.tokens.accentSolid,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(icon * 0.24))),
          ),
          child: Icon(content.icon, size: icon * 0.48, color: theme.tokens.onAccent),
        ),
        SizedBox(height: MuseloSpace.md),
        MuseloText(content.title, size: IosType.ptTitle2, fontWeight: IosType.bold, color: IosColors.label(theme), textAlign: TextAlign.center),
        SizedBox(height: MuseloSpace.xs),
        MuseloText(content.subtitle, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
        if (content.chips.isNotEmpty) ...[
          SizedBox(height: MuseloSpace.md),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: MuseloSpace.sm,
            runSpacing: MuseloSpace.sm,
            children: [for (final c in content.chips) _Chip(c)],
          ),
        ],
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  const _Chip(this.label);
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm + 2, vertical: scaleSizeH(3)),
      decoration: ShapeDecoration(color: theme.tokens.accentWash, shape: const StadiumBorder()),
      child: MuseloText(label, size: IosType.ptCaption1, fontWeight: IosType.semibold, color: IosColors.tint(theme), style: TextStyle(fontFamily: _mono)),
    );
  }
}

// 目录：每节一行，点击滚动到对应小节。
class _Toc extends StatelessWidget {
  final List<DocSection> sections;
  final void Function(String id) onTap;
  const _Toc({required this.sections, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosSection(
      header: context.t('user_api_doc_toc'),
      children: [
        for (final (i, s) in sections.indexed)
          IosRow(
            title: s.title,
            chevron: true,
            leading: SizedBox(
              width: scaleSizeW(22),
              child: MuseloText(
                (i + 1).toString().padLeft(2, '0'),
                size: IosType.ptFootnote,
                fontWeight: IosType.semibold,
                color: IosColors.tertiaryLabel(theme),
                style: TextStyle(fontFamily: _mono),
              ),
            ),
            onTap: () => onTap(s.id),
          ),
      ],
    );
  }
}

// 小节标题：序号眉标 + 标题。API 名称的公共前缀弱化显示，突出末段。
class _SectionTitle extends StatelessWidget {
  final int index;
  final DocSection section;
  const _SectionTitle({required this.index, required this.section});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final Widget title;
    if (section.code) {
      final dot = section.title.lastIndexOf('.');
      title = MuseloRichText(
        TextSpan(children: [
          TextSpan(
            text: section.title.substring(0, dot + 1),
            style: TextStyle(color: IosColors.tertiaryLabel(theme), fontWeight: IosType.medium),
          ),
          TextSpan(text: section.title.substring(dot + 1)),
        ]),
        style: TextStyle(fontFamily: _mono, fontSize: setSpText(IosType.ptHeadline), fontWeight: IosType.bold, color: IosColors.label(theme), height: 1.3),
      );
    } else {
      title = MuseloText(section.title, size: IosType.ptTitle3, fontWeight: IosType.bold, color: IosColors.label(theme), style: const TextStyle(height: 1.3));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MuseloText(
          '§ ${index.toString().padLeft(2, '0')}',
          size: IosType.ptCaption1,
          fontWeight: IosType.semibold,
          color: IosColors.tint(theme),
          style: TextStyle(fontFamily: _mono, letterSpacing: 0.5),
        ),
        SizedBox(height: scaleSizeH(4)),
        title,
      ],
    );
  }
}

class _Blocks extends StatelessWidget {
  final List<DocBlock> blocks;
  const _Blocks(this.blocks);
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in blocks.indexed) ...[
          if (i > 0) SizedBox(height: MuseloSpace.md),
          switch (b) {
            DocText(:final text) => _Paragraph(text),
            DocCode() => DocCodeBlock(b),
            DocList(:final items) => _ListBlock(items),
            DocNote() => _Note(b),
            DocEvent() => _EventCard(b),
          },
        ],
      ],
    );
  }
}

// 把反引号包住的片段转成等宽、强调色、浅底的行内代码。
TextSpan _inline(BuildContext context, String text, {Color? color}) {
  final theme = context.theme;
  final parts = text.split('`');
  return TextSpan(
    style: color == null ? null : TextStyle(color: color),
    children: [
      for (final (i, p) in parts.indexed)
        if (p.isNotEmpty)
          i.isOdd
              ? TextSpan(
                  text: ' $p ',
                  style: TextStyle(
                    fontFamily: _mono,
                    fontSize: setSpText(_ptBody - 1.5),
                    color: IosColors.tint(theme),
                    backgroundColor: IosColors.tint(theme).withValues(alpha: theme.isDark ? 0.16 : 0.08),
                  ),
                )
              : TextSpan(text: p),
    ],
  );
}

TextStyle _bodyStyle(BuildContext context, {double? pt, Color? color}) => TextStyle(
      fontSize: setSpText(pt ?? _ptBody),
      height: _bodyHeight,
      color: color ?? IosColors.label(context.theme),
    );

class _Paragraph extends StatelessWidget {
  final String text;
  const _Paragraph(this.text);
  @override
  Widget build(BuildContext context) => MuseloRichText(_inline(context, text), style: _bodyStyle(context));
}

// 形如 "`term`：说明" 的条目按定义项排版。
final _defPattern = RegExp(r'^`([^`]+)`：(.*)$', dotAll: true);

class _ListBlock extends StatelessWidget {
  final List<DocItem> items;
  const _ListBlock(this.items);

  @override
  Widget build(BuildContext context) {
    final allDefs = items.every((it) => _defPattern.hasMatch(it.text));
    if (allDefs) {
      return IosCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, it) in items.indexed) ...[
              if (i > 0) _Hairline(indent: MuseloSpace.lg),
              Padding(
                padding: EdgeInsetsDirectional.only(start: MuseloSpace.lg + MuseloSpace.lg * it.level, end: MuseloSpace.lg, top: MuseloSpace.md, bottom: MuseloSpace.md),
                child: _Definition(it.text),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, it) in items.indexed) ...[
          if (i > 0) SizedBox(height: MuseloSpace.sm),
          _Bullet(it),
        ],
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  final DocItem item;
  const _Bullet(this.item);
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final line = setSpText(_ptBody) * _bodyHeight;
    final dot = scaleSizeW(6);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: MuseloSpace.lg * item.level),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: scaleSizeW(18),
            height: line,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(width: dot, height: dot, decoration: BoxDecoration(color: IosColors.tint(theme), shape: BoxShape.circle)),
            ),
          ),
          Expanded(child: MuseloRichText(_inline(context, item.text), style: _bodyStyle(context))),
        ],
      ),
    );
  }
}

// 定义项：上行是等宽术语（文档的公共前缀弱化），下行是说明。
class _Definition extends StatelessWidget {
  final String text;
  const _Definition(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final prefix = _DocScope.prefixOf(context);
    final m = _defPattern.firstMatch(text)!;
    final term = m.group(1)!;
    final desc = m.group(2)!.trim();
    final dimmed = prefix != null && term.startsWith(prefix) && term.length > prefix.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MuseloRichText(
          TextSpan(children: [
            if (dimmed) TextSpan(text: prefix, style: TextStyle(color: IosColors.tertiaryLabel(theme), fontWeight: IosType.regular)),
            TextSpan(text: dimmed ? term.substring(prefix.length) : term),
          ]),
          style: TextStyle(fontFamily: _mono, fontSize: setSpText(IosType.ptSubhead - 1), fontWeight: IosType.semibold, color: IosColors.tint(theme), height: 1.4),
        ),
        if (desc.isNotEmpty) ...[
          SizedBox(height: scaleSizeH(3)),
          MuseloRichText(
            _inline(context, desc),
            style: _bodyStyle(context, pt: IosType.ptSubhead, color: IosColors.secondaryLabel(theme)).copyWith(height: 1.55),
          ),
        ],
      ],
    );
  }
}

class _Hairline extends StatelessWidget {
  final double indent;
  const _Hairline({this.indent = 0});
  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsetsDirectional.only(start: indent),
        height: IosMetrics.hairline(context),
        color: IosColors.separator(context.theme),
      );
}

// 提示框：信息用强调色底，警告用警示色底。
class _Note extends StatelessWidget {
  final DocNote note;
  const _Note(this.note);
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final warn = note.kind == DocNoteKind.warning;
    final color = warn ? theme.tokens.warning : IosColors.tint(theme);
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.md, MuseloSpace.md, MuseloSpace.lg, MuseloSpace.md),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: theme.isDark ? 0.16 : 0.10),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(MuseloRadius.md),
          side: BorderSide(color: color.withValues(alpha: 0.28), width: IosMetrics.hairline(context)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: setSpText(IosType.ptSubhead) * 1.55,
            child: Icon(warn ? CupertinoIcons.exclamationmark_triangle_fill : CupertinoIcons.info_circle_fill, size: scaleSizeW(17), color: color),
          ),
          SizedBox(width: MuseloSpace.sm),
          Expanded(
            child: MuseloRichText(_inline(context, note.text), style: _bodyStyle(context, pt: IosType.ptSubhead).copyWith(height: 1.55)),
          ),
        ],
      ),
    );
  }
}

// 事件卡片：名称徽标 + 概述，下面是逐层缩进的参数说明。
class _EventCard extends StatelessWidget {
  final DocEvent event;
  const _EventCard(this.event);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.lg, MuseloSpace.md + 2, MuseloSpace.lg, MuseloSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(CupertinoIcons.bolt_fill, size: scaleSizeW(14), color: IosColors.tint(theme)),
                  SizedBox(width: scaleSizeW(6)),
                  if (event.prefix.isNotEmpty)
                    MuseloText(event.prefix, size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme), style: TextStyle(fontFamily: _mono)),
                  Flexible(
                    child: MuseloText(event.name, size: IosType.ptBody, fontWeight: IosType.bold, color: IosColors.label(theme), style: TextStyle(fontFamily: _mono)),
                  ),
                ]),
                SizedBox(height: MuseloSpace.sm),
                MuseloRichText(_inline(context, event.summary), style: _bodyStyle(context, pt: IosType.ptSubhead).copyWith(height: 1.55)),
              ],
            ),
          ),
          if (event.items.isNotEmpty) ...[
            _Hairline(indent: MuseloSpace.lg),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.lg, MuseloSpace.sm, MuseloSpace.lg, MuseloSpace.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final it in event.items) _EventItem(it)]),
            ),
          ],
        ],
      ),
    );
  }
}

class _EventItem extends StatelessWidget {
  final DocItem item;
  const _EventItem(this.item);
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final body = _defPattern.hasMatch(item.text)
        ? _Definition(item.text)
        : MuseloRichText(_inline(context, item.text), style: _bodyStyle(context, pt: IosType.ptSubhead).copyWith(height: 1.55));
    if (item.level == 0) return Padding(padding: EdgeInsets.only(top: MuseloSpace.sm), child: body);
    // 嵌套项：左侧细竖线表示从属关系。
    return Padding(
      padding: EdgeInsetsDirectional.only(start: MuseloSpace.md * (item.level - 1) + scaleSizeW(2), top: MuseloSpace.sm),
      child: Container(
        padding: EdgeInsetsDirectional.only(start: MuseloSpace.md),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: IosColors.tint(theme).withValues(alpha: 0.35), width: scaleSizeW(2)))),
        child: body,
      ),
    );
  }
}

// 代码区配色：默认 GitHub 风格（保证在任何主题下都清晰可读）；主题脚本的 `code` 段可逐项覆盖。
class _CodePalette {
  final Color surface, header, border, gutter, gutterBg;
  final Color plain, comment, docTag, keyword, constant, string, number, func, prop;
  const _CodePalette({
    required this.surface,
    required this.header,
    required this.border,
    required this.gutter,
    required this.gutterBg,
    required this.plain,
    required this.comment,
    required this.docTag,
    required this.keyword,
    required this.constant,
    required this.string,
    required this.number,
    required this.func,
    required this.prop,
  });

  static const light = _CodePalette(
    surface: Color(0xFFF6F8FA),
    header: Color(0xFFEDF0F3),
    border: Color(0xFFD8DEE4),
    gutter: Color(0xFF8C959F),
    gutterBg: Color(0xFFF0F3F6),
    plain: Color(0xFF1F2328),
    comment: Color(0xFF6E7781),
    docTag: Color(0xFF116329),
    keyword: Color(0xFFCF222E),
    constant: Color(0xFF0550AE),
    string: Color(0xFF0A3069),
    number: Color(0xFF0550AE),
    func: Color(0xFF8250DF),
    prop: Color(0xFF953800),
  );
  static const dark = _CodePalette(
    surface: Color(0xFF161B22),
    header: Color(0xFF1F252E),
    border: Color(0xFF30363D),
    gutter: Color(0xFF6E7681),
    gutterBg: Color(0xFF12161C),
    plain: Color(0xFFE6EDF3),
    comment: Color(0xFF8B949E),
    docTag: Color(0xFF7EE787),
    keyword: Color(0xFFFF7B72),
    constant: Color(0xFF79C0FF),
    string: Color(0xFFA5D6FF),
    number: Color(0xFF79C0FF),
    func: Color(0xFFD2A8FF),
    prop: Color(0xFFFFA657),
  );

  static final Expando<_CodePalette> _cache = Expando<_CodePalette>('CodePalette');

  /// 当前主题的代码配色，按主题实例缓存。
  static _CodePalette of(MuseloTheme theme) => _cache[theme] ??= _build(theme);

  static _CodePalette _build(MuseloTheme theme) {
    final b = theme.isDark ? dark : light;
    final raw = theme.raw['code'];
    if (raw is! Map || raw.isEmpty) return b;
    Color c(String key, Color def) {
      final v = raw[key];
      return v == null || v == '' ? def : parseColor(v.toString(), def);
    }

    return _CodePalette(
      surface: c('surface', b.surface),
      header: c('header', b.header),
      border: c('border', b.border),
      gutter: c('gutter', b.gutter),
      gutterBg: c('gutterBg', b.gutterBg),
      plain: c('plain', b.plain),
      comment: c('comment', b.comment),
      docTag: c('docTag', b.docTag),
      keyword: c('keyword', b.keyword),
      constant: c('constant', b.constant),
      string: c('string', b.string),
      number: c('number', b.number),
      func: c('func', b.func),
      prop: c('prop', b.prop),
    );
  }
}

enum _Tok { plain, comment, docTag, keyword, constant, string, number, func, prop }

// JS 高亮的分组顺序：1 注释、2 字符串、3 关键字、4 字面量常量、5 数字、6 标识符。
final _jsPattern = RegExp(
  r'''(//[^\n]*|/\*[\s\S]*?\*/)'''
  r'''|('(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"|`(?:\\.|[^`\\])*`)'''
  r'''|\b(const|let|var|return|if|else|switch|case|default|break|continue|new|function|async|await|try|catch|finally|throw|for|while|do|of|in|class|extends|import|export|from|typeof|instanceof|this|delete|void|yield)\b'''
  r'''|\b(true|false|null|undefined|NaN|Infinity)\b'''
  r'''|\b(0[xX][0-9a-fA-F]+|\d+(?:\.\d+)?)\b'''
  r'''|([A-Za-z_$][\w$]*)''',
);

// Shell 高亮：1 注释、2 字符串、3 命令行选项。
final _shellPattern = RegExp(r'''(#[^\n]*)|('(?:[^'\n])*'|"(?:\\.|[^"\\\n])*")|(--?[A-Za-z][\w-]*)''');

final _docTagPattern = RegExp(r'@[\w:-]+');
final _constName = RegExp(r'^[A-Z][A-Z0-9_]+$');

// 轻量词法着色：只用正则切分，返回 (文本, 类型) 片段，够阅读用即可。
List<(String, _Tok)> _tokenize(String code, String language) {
  final out = <(String, _Tok)>[];
  void add(String text, _Tok t) {
    if (text.isEmpty) return;
    if (t == _Tok.comment) {
      // 注释里的 @name 这类标签单独着色。
      var last = 0;
      for (final m in _docTagPattern.allMatches(text)) {
        if (m.start > last) out.add((text.substring(last, m.start), _Tok.comment));
        out.add((m.group(0)!, _Tok.docTag));
        last = m.end;
      }
      if (last < text.length) out.add((text.substring(last), _Tok.comment));
      return;
    }
    out.add((text, t));
  }

  final shell = language.toLowerCase() == 'shell';
  var last = 0;
  for (final m in (shell ? _shellPattern : _jsPattern).allMatches(code)) {
    if (m.start > last) add(code.substring(last, m.start), _Tok.plain);
    final text = m.group(0)!;
    if (shell) {
      add(text, m.group(1) != null ? _Tok.comment : (m.group(2) != null ? _Tok.string : _Tok.keyword));
    } else if (m.group(1) != null) {
      add(text, _Tok.comment);
    } else if (m.group(2) != null) {
      add(text, _Tok.string);
    } else if (m.group(3) != null) {
      add(text, _Tok.keyword);
    } else if (m.group(4) != null) {
      add(text, _Tok.constant);
    } else if (m.group(5) != null) {
      add(text, _Tok.number);
    } else {
      // 标识符：看后面紧跟的字符决定是函数调用还是对象键；全大写名按常量着色。
      var k = m.end;
      while (k < code.length && (code[k] == ' ' || code[k] == '\t')) {
        k++;
      }
      final next = k < code.length ? code[k] : '';
      final prevDot = m.start > 0 && code[m.start - 1] == '.';
      if (next == '(') {
        add(text, _Tok.func);
      } else if (next == ':' && !prevDot && (k + 1 >= code.length || code[k + 1] != ':')) {
        add(text, _Tok.prop);
      } else if (_constName.hasMatch(text)) {
        add(text, _Tok.constant);
      } else {
        add(text, _Tok.plain);
      }
    }
    last = m.end;
  }
  if (last < code.length) add(code.substring(last), _Tok.plain);
  return out;
}

// 把片段按换行切成逐行，跨行的注释、模板字符串会拆到各行。
List<List<(String, _Tok)>> _splitLines(List<(String, _Tok)> tokens) {
  final lines = <List<(String, _Tok)>>[[]];
  for (final (text, t) in tokens) {
    final parts = text.split('\n');
    for (final (i, p) in parts.indexed) {
      if (i > 0) lines.add([]);
      if (p.isNotEmpty) lines.last.add((p, t));
    }
  }
  return lines;
}

TextSpan _lineSpan(List<(String, _Tok)> line, _CodePalette p) => TextSpan(children: [
      for (final (text, t) in line)
        TextSpan(
          text: text,
          style: switch (t) {
            _Tok.plain => null,
            _Tok.comment => TextStyle(color: p.comment),
            _Tok.docTag => TextStyle(color: p.docTag, fontWeight: IosType.semibold),
            _Tok.keyword => TextStyle(color: p.keyword, fontWeight: IosType.semibold),
            _Tok.constant => TextStyle(color: p.constant),
            _Tok.string => TextStyle(color: p.string),
            _Tok.number => TextStyle(color: p.number),
            _Tok.func => TextStyle(color: p.func),
            _Tok.prop => TextStyle(color: p.prop),
          },
        ),
    ]);

Color _languageColor(String language) => switch (language.toLowerCase()) {
      'javascript' || 'js' => const Color(0xFFF1E05A),
      'shell' => const Color(0xFF89E051),
      'json' => const Color(0xFF8E8E93),
      _ => const Color(0xFF8E8E93),
    };

/// 代码块：头部显示语言与行数、自动换行开关、复制按钮；正文带行号栏与语法高亮。
/// 不换行时长行横向滚动；超过 24 行默认折叠为前 14 行。
class DocCodeBlock extends StatefulWidget {
  final DocCode block;
  const DocCodeBlock(this.block, {super.key});
  @override
  State<DocCodeBlock> createState() => _DocCodeBlockState();
}

class _DocCodeBlockState extends State<DocCodeBlock> {
  static const _foldAbove = 24;
  static const _foldTo = 14;
  bool _expanded = false;
  bool _wrap = false;
  bool _copied = false;
  Timer? _copiedTimer;

  late final List<List<(String, _Tok)>> _lines = _splitLines(_tokenize(widget.block.code, widget.block.language));
  bool get _foldable => _lines.length > _foldAbove;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.block.code));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final p = _CodePalette.of(theme);
    final fontSize = setSpText(IosType.ptFootnote);
    const height = 1.6;
    final strut = StrutStyle(fontFamily: _mono, fontSize: fontSize, height: height, forceStrutHeight: true);
    final base = TextStyle(fontFamily: _mono, fontSize: fontSize, height: height, color: p.plain);
    final folded = _foldable && !_expanded;
    final lines = folded ? _lines.take(_foldTo).toList() : _lines;
    final lineH = fontSize * height;
    final digits = _lines.length.toString().length;
    final gutterW = (TextPainter(
          text: TextSpan(text: '0' * digits, style: base),
          textDirection: TextDirection.ltr,
        )..layout())
            .width +
        MuseloSpace.md +
        MuseloSpace.sm;
    final vPad = MuseloSpace.md;
    final gutterStyle = base.copyWith(color: p.gutter);
    final border = BorderSide(color: p.border, width: IosMetrics.hairline(context));

    Widget gutterCell(int n) => SizedBox(
          width: gutterW,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
            child: Text('$n', textAlign: TextAlign.right, strutStyle: strut, style: gutterStyle),
          ),
        );

    final Widget code;
    if (_wrap) {
      // 逐行排版：每行带自己的行号，折行后行号仍对齐到该行首。
      code = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in lines.indexed)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  color: p.gutterBg,
                  padding: EdgeInsets.only(top: i == 0 ? vPad : 0, bottom: i == lines.length - 1 ? vPad : 0),
                  child: gutterCell(i + 1),
                ),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(border: Border(left: border)),
                    padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.md, i == 0 ? vPad : 0, MuseloSpace.md, i == lines.length - 1 ? vPad : 0),
                    child: Text.rich(_lineSpan(line, p), strutStyle: strut, style: base),
                  ),
                ),
              ],
            ),
        ],
      );
    } else {
      code = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(color: p.gutterBg, border: Border(right: border)),
              padding: EdgeInsets.symmetric(vertical: vPad),
              child: Column(children: [for (var i = 1; i <= lines.length; i++) gutterCell(i)]),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.md, vPad, MuseloSpace.lg, vPad),
                child: Text.rich(
                  TextSpan(children: [
                    for (final (i, line) in lines.indexed) ...[
                      if (i > 0) const TextSpan(text: '\n'),
                      _lineSpan(line, p),
                    ],
                  ]),
                  softWrap: false,
                  strutStyle: strut,
                  style: base,
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget headerButton({required IconData icon, required String label, required VoidCallback onPress, bool active = false, Color? color}) {
      final c = color ?? (active ? IosColors.tint(theme) : IosColors.secondaryLabel(theme));
      return Semantics(
        button: true,
        selected: active,
        label: label,
        excludeSemantics: true,
        child: MuseloTouchableOpacity(
          activeOpacity: 0.5,
          onPress: onPress,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm, vertical: MuseloSpace.sm),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: scaleSizeW(14), color: c),
              SizedBox(width: scaleSizeW(4)),
              // 标签会随状态变化（复制 → 已复制），这里直接用 Text。
              Text(label, maxLines: 1, style: TextStyle(fontSize: setSpText(IosType.ptFootnote), fontWeight: IosType.semibold, color: c)),
            ]),
          ),
        ),
      );
    }

    final langColor = _languageColor(widget.block.language);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: p.surface,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.md), side: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(color: p.header, border: Border(bottom: border)),
            padding: EdgeInsetsDirectional.only(start: MuseloSpace.md, end: MuseloSpace.xs),
            child: Row(children: [
              Container(width: scaleSizeW(8), height: scaleSizeW(8), decoration: BoxDecoration(color: langColor, shape: BoxShape.circle)),
              SizedBox(width: scaleSizeW(6)),
              MuseloText(widget.block.language, size: IosType.ptCaption1, fontWeight: IosType.semibold, color: IosColors.secondaryLabel(theme)),
              if (widget.block.title != null) ...[
                SizedBox(width: MuseloSpace.sm),
                Flexible(
                  child: MuseloText(widget.block.title!, size: IosType.ptCaption1, color: IosColors.secondaryLabel(theme), numberOfLines: 1, style: TextStyle(fontFamily: _mono)),
                ),
              ],
              SizedBox(width: MuseloSpace.sm),
              MuseloText(context.t('user_api_doc_lines', {'n': _lines.length}), size: IosType.ptCaption1, color: IosColors.tertiaryLabel(theme)),
              const Spacer(),
              headerButton(
                icon: CupertinoIcons.arrow_turn_down_left,
                label: context.t('user_api_doc_wrap'),
                active: _wrap,
                onPress: () {
                  IosHaptics.selection();
                  setState(() => _wrap = !_wrap);
                },
              ),
              headerButton(
                icon: _copied ? CupertinoIcons.checkmark_alt : CupertinoIcons.doc_on_doc,
                label: context.t(_copied ? 'user_api_doc_copied_short' : 'user_api_doc_copy'),
                color: _copied ? theme.tokens.success : IosColors.tint(theme),
                onPress: _copy,
              ),
            ]),
          ),
          if (!folded)
            code
          else
            // 折叠时底部渐隐，提示下面还有内容。
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                stops: [0, 1 - (lineH * 3 / rect.height).clamp(0.0, 1.0), 1],
              ).createShader(rect),
              child: code,
            ),
          if (_foldable)
            MuseloTouchableOpacity(
              activeOpacity: 0.5,
              onPress: () {
                setState(() => _expanded = !_expanded);
              },
              child: Container(
                decoration: BoxDecoration(color: p.header, border: Border(top: border)),
                padding: EdgeInsets.symmetric(vertical: MuseloSpace.sm + 2),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  MuseloText(
                    _expanded ? context.t('user_api_doc_collapse') : context.t('user_api_doc_expand', {'n': _lines.length}),
                    size: IosType.ptFootnote,
                    fontWeight: IosType.semibold,
                    color: IosColors.tint(theme),
                  ),
                  SizedBox(width: scaleSizeW(4)),
                  Icon(_expanded ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: scaleSizeW(12), color: IosColors.tint(theme)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

// 页脚：出处说明和查看原文入口；没有链接时只显示说明文字。
class _Footer extends StatelessWidget {
  final DocContent content;
  const _Footer({required this.content});
  @override
  Widget build(BuildContext context) {
    final url = content.footerUrl;
    if (url == null) {
      final pad = IosMetrics.groupInset + IosMetrics.rowInset;
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(pad, 0, pad, scaleSizeH(22)),
        child: MuseloText(content.footer!, size: IosType.ptFootnote, color: IosColors.secondaryLabel(context.theme)),
      );
    }
    return IosSection(
      footer: content.footer,
      children: [

          IosRow(
            title: content.footerLinkLabel ?? url,
            tinted: true,
            leading: Icon(CupertinoIcons.globe, size: scaleSizeW(20), color: IosColors.tint(context.theme)),
            onTap: () => openUrl(url),
          ),
      ],
    );
  }
}
