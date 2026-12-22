import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../components/ios/ios_list.dart';
import '../../../../../core/plugin_scripts.dart' show rescanPluginScripts;
import '../../../../../lang/i18n.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../../utils/plugin_folders.dart';
import '../../../../../utils/tools.dart' show clipboardWriteText, toast;

/// 「脚本文件夹」分组：显示某类脚本所在的 `plugins/<种类>-source` 文件夹，
/// PC 上点击打开文件夹，手机上点击复制路径；另有「重新载入脚本」。
class PluginFolderSection extends StatefulWidget {
  final PluginKind kind;
  const PluginFolderSection({super.key, required this.kind});

  @override
  State<PluginFolderSection> createState() => _PluginFolderSectionState();
}

class _PluginFolderSectionState extends State<PluginFolderSection> {
  var _busy = false;

  Future<void> _open(String path) async {
    if (isDesktopPlatform) {
      try {
        await Directory(path).create(recursive: true);
        if (await launchUrl(Uri.file(path))) return;
      } catch (_) {}
    }
    clipboardWriteText(path);
    toast(i18n.t('plugin_folder_copied'));
  }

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

  @override
  Widget build(BuildContext context) {
    if (!pluginFoldersReady) return const SizedBox.shrink();
    final path = pluginFolderPath(widget.kind);
    return IosSection(
      header: i18n.t('plugin_folder_title'),
      footer: i18n.t('plugin_folder_footer'),
      children: [
        IosRowDivided(children: [
          IosRow(
            title: widget.kind.folder,
            subtitle: path,
            leading: const IosIconTile(CupertinoIcons.folder),
            chevron: isDesktopPlatform,
            onTap: () => _open(path),
          ),
          IosRow(
            title: i18n.t('plugin_folder_rescan'),
            tinted: true,
            disabled: _busy,
            leading: const IosIconTile(CupertinoIcons.arrow_clockwise),
            onTap: _rescan,
          ),
        ]),
      ],
    );
  }
}
