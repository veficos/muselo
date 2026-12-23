import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter/widgets.dart';

import '../../components/common/button.dart';
import '../../components/common/choose_path/index.dart' show selectFile;
import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../core/common.dart' show updateSetting;
import '../../core/music_repo.dart' show refOf;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/hook.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/fs.dart' as fs;
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../home/views/setting/components/plugin_folder_section.dart';
import '../home/views/setting/settings/basic/music_repo_add_sheet.dart';
import 'adapters.dart';

/// 一类源的管理内容（设置 › 源管理的各分段、主题与均衡器页里的「管理」入口共用）。
/// 五类源同一套结构：
/// 1. 还没有任何源时的空状态卡片；
/// 2. 「内置」「已导入」与每个仓库各一组，行上是名称、状态圆点、版本 · 作者 · 来源，右侧 ⓘ 打开操作表；
///    能选用的类（音乐源、均衡器）轻点行即选用、行首打勾；
/// 3. 「添加」：从链接、剪贴板、文件导入，添加仓库；
/// 4. 脚本文件夹；5. 该类的附加设置与编写说明。
/// [componentId] 是推入子页面（查看脚本、编写说明）用的导航栈。
class SourceManageBody extends StatefulWidget {
  final SourceKind kind;
  final String? componentId;

  /// 忙碌状态变化（独立页面的导航栏据此显示转圈）。
  final ValueChanged<bool>? onBusyChanged;
  const SourceManageBody({super.key, required this.kind, this.componentId, this.onBusyChanged});

  @override
  State<SourceManageBody> createState() => _SourceManageBodyState();
}

class _SourceManageBodyState extends State<SourceManageBody> {
  late SourceAdapter _adapter = SourceAdapter.of(widget.kind);
  final _repoSheetKey = GlobalKey<MusicRepoAddSheetState>();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(SourceManageBody old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind) {
      _adapter = SourceAdapter.of(widget.kind);
      _init();
    }
  }

  void _init() {
    final adapter = _adapter;
    adapter.init().then((_) {
      if (mounted && identical(adapter, _adapter)) setState(() {});
    }, onError: (Object e, StackTrace s) => logSourceError('init ${adapter.kind.id}', e, s));
  }

  String? get _componentId => widget.componentId;

  void _setBusy(bool v) {
    if (!mounted || v == _busy) return;
    setState(() => _busy = v);
    widget.onBusyChanged?.call(v);
  }

  /// 跑一个会联网或改动数据的操作：期间界面忙碌；成功时提示 [task] 返回的文字，失败用警告框说明并可重试。
  Future<void> _run(Future<String> Function() task, {required String failTitle, String Function(Object e)? reason, bool retry = true}) async {
    if (_busy) return;
    _setBusy(true);
    try {
      final message = await task();
      if (message.isNotEmpty) toast(message, message.length > 16 ? 'long' : 'short');
    } catch (e, stack) {
      logSourceError(failTitle, e, stack);
      _setBusy(false);
      await showFailureAlert(
        failTitle,
        message: e is SourceManageException ? e.message : (reason ?? _adapter.errorText)(e),
        onRetry: retry ? () => _run(task, failTitle: failTitle, reason: reason) : null,
      );
    } finally {
      _setBusy(false);
    }
  }

  // ------------------------------------------------------------------ 添加

  Future<void> _importLink() async {
    final url = await showIosTextPrompt(
      context: context,
      title: context.t('source_manage_import_link'),
      message: context.t('source_manage_import_link_tip_${widget.kind.id}'),
      placeholder: 'https://',
      confirmLabel: context.t('source_manage_import'),
    );
    if (url == null || url.trim().isEmpty) return;
    if (!RegExp(r'^https?://\S+$').hasMatch(url.trim())) {
      await showFailureAlert(i18n.t('source_manage_import_failed'), message: i18n.t('source_manage_err_url'));
      return;
    }
    await _run(() => _adapter.importUrl(url), failTitle: i18n.t('source_manage_import_failed'));
  }

  Future<void> _importClipboard() async {
    final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      // 粘贴没有结果：用警告框说明（iOS 没有 toast）
      await showFailureAlert(i18n.t('user_api_import_paste_empty'), context: context);
      return;
    }
    // 剪贴板里是单个链接就下载，否则当作脚本正文
    await _run(() => _adapter.importText(text), failTitle: i18n.t('source_manage_import_failed'));
  }

  Future<void> _importFile() async {
    if (_busy) return;
    String? path;
    try {
      path = await selectFile(extTypes: const ['js', 'txt'], toPath: '$tempFilePath/source_import');
    } catch (e, stack) {
      logSourceError('open file', e, stack);
      await showFailureAlert(i18n.t('source_manage_import_failed'), message: i18n.t('source_manage_file_failed_tip'));
      return;
    }
    if (path == null) return;
    final file = path;
    // 选来的文件是临时拷贝，用完即删；失败时要重新选择，所以不提供重试
    await _run(() async {
      try {
        return await _adapter.importText(await fs.readFile(file));
      } finally {
        fs.unlink(file).catchError((_) {});
      }
    }, failTitle: i18n.t('source_manage_import_failed'), retry: false);
  }

  Future<void> _addRepo() async {
    // 自定义源的仓库：带进度的弹层，仓库里的脚本自动分到平台源、音乐源、音频源
    if (widget.kind.isUserApi) {
      _repoSheetKey.currentState?.show();
      return;
    }
    final url = await showIosTextPrompt(
      context: context,
      title: context.t('source_manage_add_repo'),
      message: context.t('source_manage_add_repo_tip'),
      placeholder: 'https://',
      confirmLabel: context.t('source_manage_add'),
    );
    if (url == null || url.trim().isEmpty) return;
    await _run(() => _adapter.addRepo(url), failTitle: i18n.t('source_manage_add_repo_failed'));
  }

  // ------------------------------------------------------------------ 单项与仓库

  Future<void> _openItem(SourceItem item) async {
    final componentId = _componentId;
    final extras = _adapter.extraActions(context, componentId ?? '', item);
    final canSelect = _adapter.selectable && !item.active && item.status?.tone != SourceStatusTone.failed;
    final canUpdate = _adapter.canCheckUpdate(item);
    final canRemove = _adapter.canRemove(item);
    final actions = <(String, bool, Future<void> Function())>[
      if (canSelect) (i18n.t('source_manage_use'), false, () => _adapter.select(item)),
      (i18n.t('setting_source_view_script'), false, () async => _adapter.viewScript(componentId ?? '', item)),
      for (final a in extras) (a.label, a.destructive, a.run),
      if (canUpdate)
        (i18n.t('source_manage_check_update'), false, () => _run(() => _adapter.checkUpdate(item), failTitle: i18n.t('source_manage_update_failed'))),
      if (canRemove) (i18n.t('source_manage_remove'), true, () async => _adapter.remove(context, item)),
    ];
    final r = await showIosActionSheet(
      context: context,
      title: item.name,
      message: item.meta,
      actions: [
        for (final a in actions) IosAlertAction(a.$1, destructive: a.$2),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == null || r >= actions.length || !mounted) return;
    await actions[r].$3();
  }

  Future<void> _openRepo(Map<String, dynamic> repo) async {
    final ref = refOf(repo);
    final count = _adapter.repoRemoveCount(repo['id'] as String);
    final r = await showIosActionSheet(
      context: context,
      title: ref.fullName,
      message: ref.url,
      actions: [
        IosAlertAction(i18n.t('music_repo_check_update')),
        IosAlertAction(i18n.t('music_repo_copy_url')),
        IosAlertAction(i18n.t('music_repo_remove'), destructive: true),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (!mounted) return;
    switch (r) {
      case 0:
        toast(i18n.t('music_repo_updating'));
        await _run(() => _adapter.checkRepo(repo), failTitle: i18n.t('music_repo_update_failed'));
      case 1:
        await copyRepoUrl(repo);
      case 2:
        final confirm = await showIosAlert(
          context: context,
          title: i18n.t('source_manage_repo_remove_tip', {'name': ref.fullName, 'count': '$count'}),
          actions: [
            IosAlertAction(i18n.t('cancel'), cancel: true),
            IosAlertAction(i18n.t('music_repo_remove'), destructive: true),
          ],
        );
        if (confirm == 1) await _adapter.removeRepo(repo);
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => _adapter.listen(_content);

  Widget _content(BuildContext context) {
    final kind = widget.kind;
    final items = _adapter.items;
    final repos = _adapter.supportsRepos ? _adapter.repos : const <Map<String, dynamic>>[];
    final repoIds = {for (final r in repos) r['id']?.toString()};
    final builtin = [for (final i in items) if (i.builtin) i];
    final manual = [for (final i in items) if (!i.builtin && !repoIds.contains(i.repoId)) i];
    final empty = items.isEmpty && repos.isEmpty;
    Widget row(SourceItem i) => _SourceRow(
          key: ValueKey(i.id),
          item: i,
          selectable: _adapter.selectable,
          onTap: _adapter.selectable && !i.active && i.status?.tone != SourceStatusTone.failed ? () => _adapter.select(i) : () => _openItem(i),
          onInfo: () => _openItem(i),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (kind.isUserApi) MusicRepoAddSheet(key: _repoSheetKey),
      if (empty)
        _EmptyCard(kind: kind, busy: _busy, onImport: _importLink, onAddRepo: _adapter.supportsRepos ? _addRepo : null)
      else ...[
        if (manual.isNotEmpty)
          IosSection(
            header: context.t('source_manage_installed'),
            footer: context.t('source_manage_footer_${kind.id}'),
            children: [IosRowDivided(children: [for (final i in manual) row(i)])],
          ),
        for (final repo in repos)
          _RepoSection(
            key: ValueKey(repo['id']),
            repo: repo,
            official: _adapter.isOfficialRepo(repo),
            count: _adapter.repoCount(repo['id'] as String),
            busy: _adapter.repoBusy(repo['id'] as String),
            rows: [for (final i in items) if (i.repoId == repo['id']) row(i)],
            onManage: () => _openRepo(repo),
          ),
        if (builtin.isNotEmpty)
          IosSection(
            header: context.t('source_manage_builtin'),
            footer: manual.isEmpty ? context.t('source_manage_footer_${kind.id}') : null,
            children: [IosRowDivided(children: [for (final i in builtin) row(i)])],
          ),
      ],
      _addSection(context),
      PluginFolderSection(kind: kind.pluginKind),
      // 歌曲来源名称：平台名显示原名还是别名（音乐源、平台源页都可设）
      if (kind == SourceKind.music || kind == SourceKind.platform)
        SettingValueBuilder<dynamic>(
          settingKey: 'common.sourceNameType',
          builder: (context, type) => IosSelectSection<String>(
            header: context.t('setting_basic_sourcename'),
            values: const ['real', 'alias'],
            selected: legacyJsonEqual(type, 'alias') ? 'alias' : 'real',
            labelOf: (v) => context.t('setting_basic_sourcename_$v'),
            onChanged: (v) => updateSetting({'common.sourceNameType': v}),
          ),
        ),
      _aboutSection(context),
    ]);
  }

  Widget _addSection(BuildContext context) {
    final theme = context.theme;
    final kind = widget.kind;
    final tint = IosColors.tint(theme);
    Widget icon(IconData i) => _busy
        ? SizedBox.square(dimension: scaleSizeW(22), child: CupertinoActivityIndicator(radius: scaleSizeW(8), color: IosColors.secondaryLabel(theme)))
        : Icon(i, size: scaleSizeW(22), color: tint);
    IosRow add(String title, IconData i, VoidCallback onTap) =>
        IosRow(title: title, tinted: !_busy, disabled: _busy, leading: icon(i), onTap: onTap);
    return IosSection(
      header: context.t('source_manage_add_header'),
      footer: context.t(_adapter.supportsRepos ? 'source_manage_add_footer_repo' : 'source_manage_add_footer'),
      children: [
        IosRowDivided(children: [
          add(context.t('source_manage_import_link'), CupertinoIcons.link_circle_fill, _importLink),
          add(context.t('source_manage_import_clipboard'), CupertinoIcons.doc_on_clipboard_fill, _importClipboard),
          add(context.t('source_manage_import_file'), CupertinoIcons.folder_fill, _importFile),
          if (_adapter.supportsRepos) add(context.t('source_manage_add_repo'), CupertinoIcons.cube_box_fill, _addRepo),
          if (_adapter.officialRepoUrl != null && !_adapter.officialRepoSubscribed)
            add(context.t('source_manage_subscribe_official'), CupertinoIcons.checkmark_seal_fill,
                () => _run(() => _adapter.addRepo(_adapter.officialRepoUrl!), failTitle: i18n.t('source_manage_add_repo_failed'))),
          if (kind == SourceKind.music)
            add(context.t('music_repo_guide_rerun'), CupertinoIcons.wand_stars, () => navigations.pushMusicRepoGuideScreen(_componentId)),
        ]),
      ],
    );
  }

  Widget _aboutSection(BuildContext context) {
    final kind = widget.kind;
    final componentId = _componentId;
    return IosSection(
      footer: context.t('source_manage_safety_${kind.id}'),
      children: [
        if (kind.isUserApi)
          IosRow(
            title: context.t('user_api_readme').trim().replaceAll(RegExp(r'[:：]$'), ''),
            leading: const IosIconTile(CupertinoIcons.book_fill),
            chevron: true,
            onTap: () => navigations.pushUserApiDocScreen(componentId),
          )
        else if (kind == SourceKind.theme)
          IosRow(
            title: context.t('theme_doc_title'),
            leading: const IosIconTile(CupertinoIcons.book_fill),
            chevron: true,
            onTap: () => navigations.pushThemeScriptDocScreen(componentId),
          )
        else
          IosRow(
            title: context.t('source_manage_open_equalizer'),
            leading: const IosIconTile(CupertinoIcons.slider_horizontal_3),
            chevron: true,
            onTap: () => navigations.pushEqualizerScreen(componentId),
          ),
      ],
    );
  }
}

/// 一个仓库：组标题带 owner/repo，列出其中的源，末行「管理仓库」（更新中显示转圈）。
class _RepoSection extends StatelessWidget {
  final Map<String, dynamic> repo;
  final bool official;
  final int count;
  final bool busy;
  final List<Widget> rows;
  final VoidCallback onManage;
  const _RepoSection({super.key, required this.repo, required this.official, required this.count, required this.busy, required this.rows, required this.onManage});

  static String _formatTime(dynamic ms) {
    if (ms is! num) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final ref = refOf(repo);
    final commit = repo['commit']?.toString() ?? '';
    final time = _formatTime(repo['updatedAt']);
    return IosSection(
      header: '${context.t('source_manage_repo_header')} · ${ref.fullName}${official ? ' · ${context.t('equalizer_official')}' : ''}',
      footer: [
        ref.host,
        context.t('source_manage_repo_count', {'count': '$count'}),
        if (time.isNotEmpty) context.t('source_manage_repo_updated', {'time': time}),
        if (commit.isNotEmpty) commit.length > 7 ? commit.substring(0, 7) : commit,
      ].join(' · '),
      children: [
        IosRowDivided(children: [
          ...rows,
          IosRow(
            title: context.t(busy ? 'music_repo_updating' : 'music_repo_manage'),
            tinted: !busy,
            leading: busy
                ? SizedBox.square(dimension: scaleSizeW(22), child: CupertinoActivityIndicator(radius: scaleSizeW(8), color: IosColors.secondaryLabel(theme)))
                : Icon(CupertinoIcons.ellipsis_circle_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
            onTap: busy ? null : onManage,
          ),
        ]),
      ],
    );
  }
}

/// 一项源：名称（选用中加粗）、状态圆点与文字、版本 · 作者 · 来源；右侧 ⓘ 打开操作表。
/// 能选用的类在行首留出打勾的位置（同「无线局域网」列表）。
class _SourceRow extends StatelessWidget {
  final SourceItem item;
  final bool selectable;
  final VoidCallback onTap;
  final VoidCallback onInfo;
  const _SourceRow({super.key, required this.item, required this.selectable, required this.onTap, required this.onInfo});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final status = item.status;
    final statusColor = switch (status?.tone) {
      SourceStatusTone.success => theme.tokens.success,
      SourceStatusTone.failed => theme.tokens.destructive,
      _ => theme.tokens.labelSecondary,
    };
    return Semantics(
      selected: item.active,
      child: IosRow(
        title: item.name,
        onTap: onTap,
        leading: selectable
            ? SizedBox(width: scaleSizeW(20), child: item.active ? Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(20), color: IosColors.tint(theme)) : null)
            : null,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          MuseloText(item.name, size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1, fontWeight: item.active ? MuseloType.semibold : null),
          if (item.meta.isNotEmpty || status != null) ...[
            SizedBox(height: scaleSizeH(2)),
            Row(children: [
              if (status != null) ...[
                Container(width: scaleSizeW(6), height: scaleSizeW(6), decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                SizedBox(width: scaleSizeW(4)),
                MuseloText(status.text, size: IosType.ptFootnote, color: statusColor),
                if (item.meta.isNotEmpty) MuseloText('  ·  ', size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme)),
              ],
              Flexible(child: MuseloText(item.meta, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), numberOfLines: 1)),
            ]),
          ],
        ]),
        trailing: Semantics(
          button: true,
          label: '${context.t('setting_source_manage')} ${item.name}',
          excludeSemantics: true,
          child: MuseloTouchableOpacity(
            activeOpacity: 0.5,
            onPress: onInfo,
            child: SizedBox.square(
              dimension: MuseloSize.touchTarget,
              child: Center(child: Icon(CupertinoIcons.info_circle, size: scaleSizeW(22), color: IosColors.tint(theme))),
            ),
          ),
        ),
      ),
    );
  }
}

/// 还没有任何源：图标、说明与「从链接导入」「添加仓库」按钮。
class _EmptyCard extends StatelessWidget {
  final SourceKind kind;
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback? onAddRepo;
  const _EmptyCard({required this.kind, required this.busy, required this.onImport, this.onAddRepo});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final icon = scaleSizeW(56);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, MuseloSpace.sm, IosMetrics.groupInset, scaleSizeH(22)),
      child: IosCard(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xl, vertical: MuseloSpace.xl + MuseloSpace.xs),
          child: Column(children: [
            Container(
              width: icon,
              height: icon,
              decoration: ShapeDecoration(
                color: kind.color.of(theme),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(icon * 0.26))),
              ),
              child: Icon(kind.icon, size: icon * 0.5, color: const Color(0xFFFFFFFF)),
            ),
            SizedBox(height: MuseloSpace.md),
            MuseloText(context.t('source_manage_empty_title', {'name': kind.name(context)}),
                size: MuseloType.ptTitle3, fontWeight: MuseloType.semibold, color: theme.tokens.label, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.xs),
            MuseloText(context.t('source_manage_empty_desc_${kind.id}'), size: IosType.ptFootnote, color: theme.tokens.labelSecondary, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.lg),
            GlassPillButton(context.t('source_manage_import_link'), primary: true, blur: false, icon: CupertinoIcons.link, disabled: busy, onPress: onImport),
            if (onAddRepo != null) ...[
              SizedBox(height: MuseloSpace.sm),
              GlassPillButton(context.t('source_manage_add_repo'), blur: false, icon: CupertinoIcons.cube_box, disabled: busy, onPress: onAddRepo),
            ],
          ]),
        ),
      ),
    );
  }
}

