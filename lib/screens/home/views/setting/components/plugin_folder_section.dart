import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/plugin_scripts.dart' show rescanPluginScripts;
import '../../../../../desktop/path_row.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../../utils/plugin_folders.dart';
import '../../../../../utils/tools.dart' show clipboardWriteText, toast;

/// 「脚本文件夹」分组：显示某类脚本所在的 `Plugins/<种类>-source` 文件夹，并提供「重新载入脚本」。
/// - PC：路径单行中间省略（悬停看全路径、可复制），点按在文件管理器中打开；
/// - 手机：按文件管理器中的层级显示位置（iOS「我的 iPhone › Muselo › Plugins › …」，Android「内部存储 › Android › …」），
///   点按复制完整路径；iOS 另有「在『文件』中打开」直接跳到该文件夹。
/// 插件文件夹尚未就绪时不显示。
class PluginFolderSection extends StatefulWidget {
  final PluginKind kind;
  const PluginFolderSection({super.key, required this.kind});

  @override
  State<PluginFolderSection> createState() => _PluginFolderSectionState();
}

class _PluginFolderSectionState extends State<PluginFolderSection> {
  var _busy = false;

  void _copy(String path) {
    clipboardWriteText(path);
    toast(i18n.t('plugin_folder_copied'));
  }

  // 桌面：确保文件夹存在后用文件管理器打开，失败时退回复制路径。
  Future<void> _openOnDesktop(String path) async {
    try {
      await Directory(path).create(recursive: true);
      if (await launchUrl(Uri.file(path))) return;
    } catch (_) {}
    _copy(path);
  }

  /// iOS：用「文件」App 的 shareddocuments:// 链接直接打开 App 自己 Documents 下的文件夹（需开启 UIFileSharingEnabled）。
  /// 打不开时退回复制路径。
  Future<void> _openInFiles(String path) async {
    try {
      await Directory(path).create(recursive: true);
      if (await launchUrl(Uri(scheme: 'shareddocuments', path: path))) return;
    } catch (_) {}
    _copy(path);
  }

  // 重新扫描插件脚本；进行中时禁用按钮并忽略重复点击。
  Future<void> _rescan() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await rescanPluginScripts();
      toast(i18n.t('plugin_folder_rescan_done'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> _segments(BuildContext context, String path) {
    final pad = MediaQuery.sizeOf(context).shortestSide >= 600;
    return pluginFolderDisplaySegments(
      path,
      ios: Platform.isIOS,
      android: Platform.isAndroid,
      docsDir: Platform.isIOS ? pluginsRoot.parent.path : null,
      deviceLabel: i18n.t(pad ? 'plugin_folder_on_ipad' : 'plugin_folder_on_iphone'),
      storageLabel: i18n.t('plugin_folder_internal_storage'),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!pluginFoldersReady) return const SizedBox.shrink();
    final path = pluginFolderPath(widget.kind);
    final reload = IosRow(
      title: i18n.t('plugin_folder_rescan'),
      tinted: true,
      disabled: _busy,
      leading: const IosIconTile(CupertinoIcons.arrow_clockwise),
      onTap: _rescan,
    );
    if (isDesktopPlatform) {
      return IosSection(
        header: i18n.t('plugin_folder_title'),
        footer: i18n.t('plugin_folder_footer'),
        children: [
          IosRowDivided(children: [
            DesktopPathRow(
              path: path,
              title: widget.kind.folder,
              leading: const IosIconTile(CupertinoIcons.folder),
              onOpen: () => _openOnDesktop(path),
            ),
            reload,
          ]),
        ],
      );
    }
    final theme = context.theme;
    final segments = _segments(context, path);
    return IosSection(
      header: i18n.t('plugin_folder_title'),
      footer: [
        i18n.t('plugin_folder_footer'),
        if (Platform.isAndroid) i18n.t('plugin_folder_android_tip'),
      ].join('\n'),
      children: [
        IosRowDivided(children: [
          Semantics(
            button: true,
            label: '${segments.join(' ')}. ${i18n.t('plugin_folder_copy_path')}',
            excludeSemantics: true,
            child: IosRow(
              title: widget.kind.folder,
              leading: const IosIconTile(CupertinoIcons.folder_fill),
              onTap: () => _copy(path),
              trailing: Icon(CupertinoIcons.doc_on_doc, size: scaleSizeW(20), color: IosColors.tint(theme)),
              content: _Breadcrumb(segments: segments),
            ),
          ),
          if (Platform.isIOS)
            IosRow(
              title: i18n.t('plugin_folder_open_in_files'),
              tinted: true,
              leading: const IosIconTile(CupertinoIcons.folder_badge_plus),
              onTap: () => _openInFiles(path),
            ),
          reload,
        ]),
      ],
    );
  }
}

/// 文件夹位置：最后一级（文件夹名）粗体单独一行，下一行是它所在的位置（用 › 连接，可折行）。
class _Breadcrumb extends StatelessWidget {
  final List<String> segments;
  const _Breadcrumb({required this.segments});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = segments.isEmpty ? '' : segments.last;
    final parent = segments.length > 1 ? segments.sublist(0, segments.length - 1).join(' › ') : '';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      MuseloText(name, size: IosType.ptBody, fontWeight: IosType.semibold, color: IosColors.label(theme), numberOfLines: 1),
      if (parent.isNotEmpty) ...[
        SizedBox(height: scaleSizeH(2)),
        MuseloText(parent, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
      ],
    ]);
  }
}
