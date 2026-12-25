import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../components/common/text.dart';
import '../components/ios/ios_list.dart';
import '../components/ios/ios_pull_down_menu.dart';
import '../components/ios/ios_theme.dart';
import '../lang/i18n.dart';
import '../theme/theme.dart';
import '../theme/typography.dart';
import '../utils/pixel_ratio.dart';
import '../utils/tools.dart' show clipboardWriteText, toast;
import 'shell/controls.dart';

/// 把路径拆成「所在位置」和「/文件夹名」两段，用于中间省略显示：位置过长时在其末尾省略，
/// 文件夹名（连同前面的分隔符）尽量完整保留。末尾多余的分隔符会去掉；根目录（`/`、`C:\`）整体作为文件夹名返回。
(String, String) splitDisplayPath(String path) {
  var p = path;
  while (p.length > 1 && (p.endsWith('/') || p.endsWith(r'\')) && !RegExp(r'^[A-Za-z]:[\\/]$').hasMatch(p)) {
    p = p.substring(0, p.length - 1);
  }
  final i = p.lastIndexOf(RegExp(r'[\\/]'));
  if (i <= 0 || i == p.length - 1) return ('', p);
  return (p.substring(0, i), p.substring(i));
}

/// 路径最后一级的名字（`D:\Muselo\Plugins` → `Plugins`）；只有根目录时返回原文。
String pathLeafName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

/// PC 设置中的文件夹路径行：第一行显示文件夹名（可带「默认」等标记），第二行单行显示完整路径，
/// 放不下时中间省略（保留开头的盘符 / 根与结尾的文件夹名）。悬停显示完整路径的提示和复制按钮；
/// 右键菜单可复制路径，或在给了 [onOpen] 时在文件管理器中打开；给了 [onOpen] 时轻点整行也会打开。
class DesktopPathRow extends StatefulWidget {
  final String path;

  /// 第一行标题，默认取路径最后一级。
  final String? title;
  final Widget? leading;

  /// 标题后的次要标记，如「默认」。
  final String? badge;

  /// 行尾的自定义控件（如移除按钮），排在复制按钮之后。
  final Widget? trailing;
  final VoidCallback? onOpen;
  const DesktopPathRow({super.key, required this.path, this.title, this.leading, this.badge, this.trailing, this.onOpen});

  @override
  State<DesktopPathRow> createState() => _DesktopPathRowState();
}

class _DesktopPathRowState extends State<DesktopPathRow> {
  var _hover = false;

  void _copy() {
    clipboardWriteText(widget.path);
    toast(i18n.t('plugin_folder_copied'));
  }

  Future<void> _menu(Offset at) async {
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: Rect.fromLTWH(at.dx, at.dy, 1, 1),
      sections: [
        IosMenuSection([
          IosMenuItem('copy', i18n.t('path_copy'), icon: CupertinoIcons.doc_on_doc),
          if (widget.onOpen != null) IosMenuItem('open', i18n.t('local_music_open_folder'), icon: CupertinoIcons.folder),
        ]),
      ],
    );
    if (id == 'copy') _copy();
    if (id == 'open') widget.onOpen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final title = widget.title ?? pathLeafName(widget.path);
    final secondary = IosColors.secondaryLabel(theme);
    final content = Semantics(
      label: '$title, ${widget.path}',
      excludeSemantics: true,
      child: DesktopTooltip(
        message: widget.path,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: MuseloText(title, size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1)),
            if (widget.badge != null && widget.badge!.isNotEmpty) ...[
              const SizedBox(width: 6),
              MuseloText(widget.badge!, size: IosType.ptFootnote, color: secondary, numberOfLines: 1),
            ],
          ]),
          SizedBox(height: scaleSizeH(2)),
          _MiddleEllipsisPath(path: widget.path, color: secondary),
        ]),
      ),
    );
    final copy = AnimatedOpacity(
      opacity: _hover ? 1 : 0,
      duration: const Duration(milliseconds: 120),
      child: DesktopIconButton(
        label: i18n.t('path_copy'),
        size: 26,
        onTap: _copy,
        child: Icon(CupertinoIcons.doc_on_doc, size: 15, color: secondary),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (d) => _menu(d.globalPosition),
        child: IosRow(
          title: title,
          leading: widget.leading,
          content: content,
          minHeight: IosMetrics.rowWithSubtitle,
          onTap: widget.onOpen,
          chevron: widget.onOpen != null && widget.trailing == null,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [copy, if (widget.trailing != null) widget.trailing!]),
        ),
      ),
    );
  }
}

/// 单行路径：位置段在末尾省略，文件夹名段最多占七成宽度，两段合起来就形成中间省略。
class _MiddleEllipsisPath extends StatelessWidget {
  final String path;
  final Color color;
  const _MiddleEllipsisPath({required this.path, required this.color});

  @override
  Widget build(BuildContext context) {
    final (head, tail) = splitDisplayPath(path);
    final style = TextStyle(fontSize: setSpText(IosType.ptFootnote), fontFamily: museloTypography.family, color: color);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: kMaxSystemTextScale);
    // 位置段放不下时会占满分到的宽度，靠右对齐让省略号紧贴后面的文件夹名。
    Text text(String s, {TextAlign? align}) =>
        Text(s, style: style, textScaler: scaler, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textAlign: align);
    return LayoutBuilder(
      builder: (context, box) => Row(children: [
        if (head.isNotEmpty) Flexible(child: text(head, align: TextAlign.end)),
        ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * (head.isEmpty ? 1 : 0.7)), child: text(tail)),
      ]),
    );
  }
}
