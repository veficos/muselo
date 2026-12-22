import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter/widgets.dart';
import '../home/views/setting/components/plugin_folder_section.dart';
import '../../utils/plugin_folders.dart' show PluginKind;

import '../../components/common/choose_path/index.dart' show selectFile;
import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../core/theme.dart' as core_theme;
import '../../core/theme_engine/registry.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/themes/index.dart';
import '../../utils/fs.dart' as fs;
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';

/// 检查导入主题的来源是否有新版本，有则更新；结果用提示告知。
Future<void> checkThemeUpdate(BuildContext context, ThemeScript s) async {
  toast(i18n.t('theme_update_checking'));
  try {
    final next = await updateThemeFromSource(s.id);
    if (next == null) {
      toast(i18n.t('theme_update_latest'));
      return;
    }
    toast(i18n.t('theme_update_done', {'name': next.name}));
    await _refreshIfActive(next.id);
  } catch (e) {
    // 检查更新是用户点的操作：失败用警告框说明并可重试；原始错误（HTTP 状态、脚本报错）只写日志
    log.error('theme update (${s.id}) failed: $e');
    await showFailureAlert(i18n.t('theme_update_failed'), message: _themeErrorReason(e, update: true), onRetry: () => checkThemeUpdate(context, s));
  }
}

/// 导入 / 更新主题失败时给用户看的原因：注册表自己抛出的本地化说明（脚本为空、超过大小、缺少 @name 等）
/// 可以直接展示；HTTP 状态码、脚本运行报错等原始信息用户看不懂，改为通用说明（原文已写入日志）。
String _themeErrorReason(Object e, {bool update = false}) {
  if (e is ThemeException) {
    final known = [
      i18n.t('theme_import_err_empty'),
      i18n.t('theme_import_err_too_large'),
      i18n.t('theme_import_err_no_name'),
      i18n.t('theme_import_err_url'),
      i18n.t('theme_import_err_too_many', {'max': maxImportedThemes}),
    ];
    if (known.contains(e.message)) return e.message;
  }
  return i18n.t(update ? 'failure_check_network' : 'theme_import_failed_tip');
}

/// 确认后删除导入的主题；若它正被某一侧使用，该侧回退到默认主题。返回是否已删除。
Future<bool> confirmRemoveTheme(BuildContext context, ThemeScript s) async {
  final r = await showIosAlert(
    context: context,
    title: i18n.t('theme_remove_title'),
    message: i18n.t('theme_remove_message', {'name': s.name}),
    actions: [
      IosAlertAction(i18n.t('cancel'), cancel: true),
      IosAlertAction(i18n.t('theme_remove'), destructive: true),
    ],
  );
  if (r != 1) return false;
  final used = slotThemeId(false) == s.id || slotThemeId(true) == s.id;
  await removeThemeScript(s.id);
  if (slotThemeId(false) == s.id) await core_theme.selectTheme(defaultLightThemeId, dark: false);
  if (slotThemeId(true) == s.id) await core_theme.selectTheme(defaultDarkThemeId, dark: true);
  if (used) await core_theme.refreshTheme();
  return true;
}

Future<void> _refreshIfActive(String id) async {
  if (slotThemeId(isEffectiveDark()) == id) await core_theme.refreshTheme();
}

/// 主题管理页：从链接、剪贴板或文件导入主题脚本，管理已导入的主题。
class ThemeManage extends StatefulWidget {
  final String componentId;
  const ThemeManage({super.key, required this.componentId});

  @override
  State<ThemeManage> createState() => _ThemeManageState();
}

class _ThemeManageState extends State<ThemeManage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    themeRegistryRevision.addListener(_changed);
    initThemeRegistry().then((_) => _changed());
  }

  @override
  void dispose() {
    themeRegistryRevision.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _pop() => navigations.pop(widget.componentId);

  /// [retry]：失败后能否原样再试一次（链接、剪贴板可以；文件是临时拷贝，用完即删，要重新选择）。
  Future<void> _run(Future<ThemeScript> Function() task, {bool retry = true}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final s = await task();
      toast(i18n.t('theme_import_success', {'name': s.name}));
      await _refreshIfActive(s.id);
    } catch (e) {
      log.error('theme import failed: $e');
      if (mounted) setState(() => _busy = false);
      await showFailureAlert(i18n.t('theme_import_failed'), message: _themeErrorReason(e), onRetry: retry ? () => _run(task) : null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fromLink() async {
    final url = await showIosTextPrompt(
      context: context,
      title: i18n.t('theme_import_link'),
      message: i18n.t('theme_import_link_tip'),
      placeholder: 'https://',
      confirmLabel: i18n.t('theme_import'),
    );
    if (url == null || url.trim().isEmpty) return;
    await _run(() => importThemeFromUrl(url));
  }

  Future<void> _fromClipboard() async {
    final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (text.isEmpty) {
      // 粘贴没有结果：用警告框说明（iOS 没有 toast）
      await showFailureAlert(i18n.t('theme_import_clipboard_empty'), context: context);
      return;
    }
    // 剪贴板里是单个链接就下载，否则当作脚本正文。
    await _run(() => RegExp(r'^https?://\S+$').hasMatch(text) ? importThemeFromUrl(text) : importThemeScript(text));
  }

  Future<void> _fromFile() async {
    if (_busy) return;
    final dir = '$tempFilePath/theme_import';
    String? path;
    try {
      path = await selectFile(extTypes: const ['js', 'txt'], toPath: dir);
    } catch (e) {
      log.error('theme import: open file failed: $e');
      await showFailureAlert(i18n.t('theme_import_failed'), message: i18n.t('theme_import_file_failed_tip'));
      return;
    }
    if (path == null) return;
    final file = path;
    await _run(() async {
      try {
        return await importThemeScript(await fs.readFile(file));
      } finally {
        fs.unlink(file).catchError((_) {});
      }
    }, retry: false);
  }

  Future<void> _openTheme(ThemeScript s) async {
    final d = await describeTheme(s);
    if (!mounted) return;
    final effective = isEffectiveDark();
    final dark = d == null || d.appearance == 'both' ? effective : d.appearance == 'dark';
    final r = await showIosActionSheet(
      context: context,
      title: s.name,
      actions: [
        IosAlertAction(i18n.t('appearance_theme_settings')),
        if (s.sourceUrl != null) IosAlertAction(i18n.t('theme_check_update')),
        IosAlertAction(i18n.t('theme_remove'), destructive: true),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || !mounted) return;
    final hasUpdate = s.sourceUrl != null;
    if (r == 0) {
      navigations.pushThemeConfigScreen(widget.componentId, s.id, dark);
    } else if (hasUpdate && r == 1) {
      await checkThemeUpdate(context, s);
    } else if (r == (hasUpdate ? 2 : 1)) {
      await confirmRemoveTheme(context, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final imported = importedThemeScripts;
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(
            title: i18n.t('appearance_theme_manage'),
            onBack: _pop,
            busy: _busy,
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40)),
              children: [
                IosSection(
                  header: i18n.t('theme_import'),
                  footer: i18n.t('theme_import_tip'),
                  children: [
                    IosRowDivided(children: [
                      IosRow(
                        title: i18n.t('theme_import_link'),
                        leading: const IosIconTile(CupertinoIcons.link),
                        chevron: true,
                        disabled: _busy,
                        onTap: _fromLink,
                      ),
                      IosRow(
                        title: i18n.t('theme_import_clipboard'),
                        leading: const IosIconTile(CupertinoIcons.doc_on_clipboard),
                        chevron: true,
                        disabled: _busy,
                        onTap: _fromClipboard,
                      ),
                      IosRow(
                        title: i18n.t('theme_import_file'),
                        leading: const IosIconTile(CupertinoIcons.folder),
                        chevron: true,
                        disabled: _busy,
                        onTap: _fromFile,
                      ),
                    ]),
                  ],
                ),
                IosSection(
                  header: i18n.t('theme_imported_list', {'count': imported.length}),
                  footer: imported.isEmpty ? i18n.t('theme_imported_empty') : i18n.t('theme_imported_tip'),
                  children: [
                    if (imported.isNotEmpty)
                      IosRowDivided(children: [
                        for (final s in imported.reversed)
                          IosRow(
                            title: s.name,
                            subtitle: _subtitle(s),
                            leading: const IosIconTile(CupertinoIcons.paintbrush),
                            chevron: true,
                            onTap: () => _openTheme(s),
                          ),
                      ]),
                  ],
                ),
                const PluginFolderSection(kind: PluginKind.theme),
                IosSection(
                  header: i18n.t('theme_safety_title'),
                  children: [
                    IosRowShell(
                      child: MuseloText(
                        i18n.t('theme_safety_tip'),
                        size: IosType.ptFootnote,
                        color: IosColors.secondaryLabel(theme),
                      ),
                    ),
                    IosRow(
                      title: i18n.t('theme_doc_title'),
                      subtitle: i18n.t('theme_doc_row_subtitle'),
                      leading: const IosIconTile(CupertinoIcons.chevron_left_slash_chevron_right),
                      chevron: true,
                      onTap: () => navigations.pushThemeScriptDocScreen(widget.componentId),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _subtitle(ThemeScript s) {
    final parts = [
      if ((s.meta.version ?? '').isNotEmpty) 'v${s.meta.version}',
      if ((s.meta.author ?? '').isNotEmpty) s.meta.author!,
      if (s.sourceUrl != null) Uri.tryParse(s.sourceUrl!)?.host ?? '',
    ].where((e) => e.isNotEmpty);
    return parts.isEmpty ? i18n.t('theme_local') : parts.join(' · ');
  }
}
