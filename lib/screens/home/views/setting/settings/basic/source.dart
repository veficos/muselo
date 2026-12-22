import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/glass/glass.dart';
import '../../../../../../components/ios/ios_alert.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../config/constant.dart';
import '../../../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../../../core/api_source.dart';
import '../../../../../../core/common.dart' show updateSetting;
import '../../../../../../core/music_repo.dart';
import '../../../../../../core/user_api.dart' show removeUserApi, setUserApiAllowShowUpdateAlert;
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../store/setting/state.dart';
import '../../../../../../store/user_api/index.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../../../../utils/music_sdk/api_source.dart' show userApiKindOf, userApiKinds;
import 'user_api_edit_modal/action.dart' show userApiImportKind;
import '../../../../../../utils/log.dart' as logger;
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import 'music_repo_add_sheet.dart';
import '../../components/plugin_folder_section.dart';
import '../../../../../../utils/plugin_folders.dart' show PluginKind;

String _versionName(String version) => RegExp(r'^\d').hasMatch(version) ? 'v$version' : version;

/// 打开导入页；[kind] 决定脚本头未声明种类的脚本归入音乐源还是音频源。
void openUserApiImport([String kind = 'music']) {
  userApiImportKind = kind;
  navigations.pushUserApiImportScreen(commonState.componentIds[ComponentIds.home]);
}

/// 音频源、平台源页面复用音乐源页面，文案换成 `setting_audio_source_*` / `setting_platform_source_*`。
String _kindKey(String kind, String key) => kind == 'music' ? key : key.replaceFirst('setting_source', 'setting_${kind}_source');

/// 每类源页面的图标。
IconData _kindIcon(String kind) => switch (kind) {
      'audio' => CupertinoIcons.headphones,
      'platform' => CupertinoIcons.square_grid_2x2_fill,
      _ => CupertinoIcons.antenna_radiowaves_left_right,
    };

/// 重新运行首次启动的设置引导（下载默认音乐仓库并挑选音乐源）。
void openMusicRepoGuide() {
  navigations.pushMusicRepoGuideScreen(commonState.componentIds[ComponentIds.home]);
}

/// 删除音乐源或音频源；删的是当前源时，退回同类剩下的第一个源。
Future<void> _remove(BuildContext context, Map<String, dynamic> api) async {
  final id = api['id']?.toString() ?? '';
  final name = api['name']?.toString() ?? '';
  final kind = userApiKindOf(api);
  final r = await showIosAlert(
    context: context,
    title: i18n.t('user_api_remove_tip', {'name': name}),
    actions: [
      IosAlertAction(i18n.t('cancel'), cancel: true),
      IosAlertAction(i18n.t(_kindKey(kind, 'setting_source_remove')), destructive: true),
    ],
  );
  if (r != 1) return;
  if (api['repo'] != null) excludeRepoSource(api);
  removeUserApi([id]).whenComplete(() {
    // 删的是当前音乐源时改选剩下的第一个；删音频源时重新加载其余音频源
    if (kind == 'music' && settingState.setting['common.apiSource'] != id) return;
    reconcileApiSources();
  }).then<void>((_) {}, onError: (Object _, StackTrace _) {});
}

Future<void> _manage(BuildContext context, Map<String, dynamic> api) async {
  final id = api['id']?.toString() ?? '';
  final name = api['name']?.toString() ?? '';
  final alert = api['allowShowUpdateAlert'] == true;
  final meta = [
    _versionName(api['version']?.toString() ?? ''),
    api['author']?.toString() ?? '',
  ].where((e) => e.isNotEmpty).join(' · ');
  final desc = api['description']?.toString() ?? '';
  final kind = userApiKindOf(api);
  final r = await showIosActionSheet(
    context: context,
    title: name,
    message: [meta, desc].where((e) => e.isNotEmpty).join('\n'),
    actions: [
      IosAlertAction(i18n.t('setting_source_view_script')),
      IosAlertAction(i18n.t(alert ? 'setting_source_update_alert_off' : 'setting_source_update_alert_on')),
      IosAlertAction(i18n.t(_kindKey(kind, 'setting_source_remove')), destructive: true),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ],
  );
  if (!context.mounted) return;
  switch (r) {
    case 0:
      navigations.pushUserApiScriptViewScreen(commonState.componentIds[ComponentIds.home], id);
    case 1:
      setUserApiAllowShowUpdateAlert(id, !alert);
    case 2:
      await _remove(context, api);
  }
}

/// 每类源页面各有一个添加仓库弹层（桌面设置窗口切页时两页可能同时存在）。
final _addRepoKeys = {for (final kind in userApiKinds) kind: GlobalKey<MusicRepoAddSheetState>()};

/// 添加仓库：仓库里的脚本按种类自动分到音乐源、音频源与平台源，与从哪个页面添加无关。
void openMusicRepoAdd([String kind = 'music']) => _addRepoKeys[kind]!.currentState?.show();

String _formatTime(dynamic ms) {
  if (ms is! num) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

Future<void> _checkRepoUpdate(Map<String, dynamic> repo) async {
  final name = refOf(repo).fullName;
  try {
    final sync = await updateMusicRepo(repo['id'] as String);
    if (sync == null || !sync.changed) {
      toast(i18n.t('music_repo_up_to_date', {'name': name}));
    } else {
      toast(i18n.t('music_repo_updated', {
        'name': name,
        'added': '${sync.added.length}',
        'updated': '${sync.updated.length}',
        'removed': '${sync.removed.length}',
      }), 'long');
    }
  } catch (e, stack) {
    // 检查更新是用户点的操作：失败用警告框说明并可重试；原始错误写日志
    logger.log.error('update music repo ($name) failed: $e\n$stack');
    await showFailureAlert(i18n.t('music_repo_update_failed'), message: musicRepoErrorText(e), onRetry: () => _checkRepoUpdate(repo));
  }
}

Future<void> _manageRepo(BuildContext context, Map<String, dynamic> repo) async {
  final ref = refOf(repo);
  final id = repo['id'] as String;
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
  if (!context.mounted) return;
  switch (r) {
    case 0:
      await _checkRepoUpdate(repo);
    case 1:
      await Clipboard.setData(ClipboardData(text: '${ref.url}.git'));
      toast(i18n.t('music_repo_url_copied'));
    case 2:
      final confirm = await showIosAlert(
        context: context,
        title: i18n.t('music_repo_remove_tip', {'name': ref.fullName, 'count': '${repoSourceCount(id)}'}),
        actions: [
          IosAlertAction(i18n.t('cancel'), cancel: true),
          IosAlertAction(i18n.t('music_repo_remove'), destructive: true),
        ],
      );
      if (confirm == 1) await removeMusicRepo(id);
  }
}

/// 音乐源、音频源或平台源（[kind]）设置页：音乐源选一个运行；音频源与平台源全部同时运行。
class Source extends StatelessWidget {
  final String kind;
  const Source({super.key, this.kind = 'music'});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isAudio = kind != 'music';
    String k(String key) => _kindKey(kind, key);
    return SettingValueBuilder<String?>(
      settingKey: 'common.apiSource',
      builder: (context, musicId) => UserApiListBuilder(
        builder: (context, allList) => ValueListenableBuilder<List<Map<String, dynamic>>>(
          valueListenable: musicRepoList,
          builder: (context, repos, _) => ValueListenableBuilder<Set<String>>(
            valueListenable: musicRepoBusy,
            builder: (context, busy, _) {
              final list = [for (final api in allList) if (userApiKindOf(api) == kind) api];
              // 音频源没有「当前源」：全部同时运行
              final activeId = isAudio ? null : musicId;
              final repoIds = {for (final r in repos) r['id']};
              final manual = [for (final api in list) if (!repoIds.contains(api['repo'])) api];
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                MusicRepoAddSheet(key: _addRepoKeys[kind]),
                if (list.isEmpty && repos.isEmpty)
                  _EmptyCard(kind: kind)
                else
                  _KindStatusBuilder(
                    kind: kind,
                    builder: (context, statusOf) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      if (manual.isNotEmpty)
                        IosSection(
                          header: context.t(k('setting_source_installed')),
                          footer: context.t(k('setting_source_footer')),
                          children: [
                            for (final api in manual)
                              _SourceRow(key: ValueKey(api['id']), api: api, active: api['id']?.toString() == activeId, status: statusOf(api['id']?.toString() ?? '')),
                          ],
                        ),
                      for (final repo in repos)
                        _RepoSection(
                          key: ValueKey(repo['id']),
                          repo: repo,
                          kind: kind,
                          sources: [for (final api in list) if (api['repo'] == repo['id']) api],
                          activeId: activeId,
                          statusOf: statusOf,
                          busy: busy.contains(repo['id']),
                        ),
                      IosSection(children: [
                        IosRow(
                          title: context.t(k('setting_source_import')),
                          tinted: true,
                          leading: Icon(CupertinoIcons.plus_circle_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
                          onTap: () => openUserApiImport(kind),
                        ),
                        IosRow(
                          title: context.t('music_repo_add'),
                          tinted: true,
                          leading: Icon(CupertinoIcons.cube_box_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
                          onTap: () => openMusicRepoAdd(kind),
                        ),
                        if (!isAudio)
                          IosRow(
                            title: context.t('music_repo_guide_rerun'),
                            tinted: true,
                            leading: Icon(CupertinoIcons.wand_stars, size: scaleSizeW(22), color: IosColors.tint(theme)),
                            onTap: openMusicRepoGuide,
                          ),
                      ]),
                    ]),
                  ),
                PluginFolderSection(kind: PluginKind.ofSourceType(kind)),
                if (!isAudio)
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
                IosSection(
                  footer: context.t('user_api_note'),
                  children: [
                    IosRow(
                      title: context.t('user_api_readme').trim().replaceAll(RegExp(r'[:：]$'), ''),
                      chevron: true,
                      onTap: () => navigations.pushUserApiDocScreen(commonState.componentIds[ComponentIds.home]),
                    ),
                  ],
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// 一个音乐仓库：组标题带 owner/repo，列出其中的源，末行「管理仓库」（更新中显示转圈）。
class _RepoSection extends StatelessWidget {
  final Map<String, dynamic> repo;
  final String kind;
  final List<Map<String, dynamic>> sources;
  final String? activeId;
  final UserApiStatus? Function(String id) statusOf;
  final bool busy;
  const _RepoSection({super.key, required this.repo, required this.kind, required this.sources, required this.activeId, required this.statusOf, required this.busy});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final ref = refOf(repo);
    final commit = repo['commit']?.toString() ?? '';
    return IosSection(
      header: '${context.t('music_repo_header')} · ${ref.fullName}',
      footer: context.t(kind == 'music' ? 'music_repo_footer' : 'music_repo_footer_$kind', {
        'host': ref.host,
        'count': '${sources.length}',
        'time': _formatTime(repo['updatedAt']),
        'commit': commit.length > 7 ? commit.substring(0, 7) : commit,
      }),
      children: [
        for (final api in sources)
          _SourceRow(key: ValueKey(api['id']), api: api, active: api['id']?.toString() == activeId, status: statusOf(api['id']?.toString() ?? '')),
        IosRow(
          title: context.t(busy ? 'music_repo_updating' : 'music_repo_manage'),
          tinted: !busy,
          leading: busy
              ? SizedBox.square(dimension: scaleSizeW(22), child: CupertinoActivityIndicator(radius: scaleSizeW(8), color: IosColors.secondaryLabel(theme)))
              : Icon(CupertinoIcons.ellipsis_circle_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
          onTap: busy ? null : () => _manageRepo(context, repo),
        ),
      ],
    );
  }
}

/// 「状态」：音乐源只有当前源显示；音频源每个都显示（全部同时运行）。
class _KindStatusBuilder extends StatelessWidget {
  final String kind;
  final Widget Function(BuildContext context, UserApiStatus? Function(String id) statusOf) builder;
  const _KindStatusBuilder({required this.kind, required this.builder});

  @override
  Widget build(BuildContext context) {
    if (kind != 'music') {
      return UserApiScriptStatusBuilder(kind: kind, builder: (context, statuses) => builder(context, (id) => statuses[id]));
    }
    return UserApiStatusBuilder(builder: (context, status) => builder(context, (_) => status));
  }
}

class _SourceRow extends StatelessWidget {
  final Map<String, dynamic> api;
  final bool active;
  final UserApiStatus? status;
  const _SourceRow({super.key, required this.api, required this.active, required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final id = api['id']?.toString() ?? '';
    final name = api['name']?.toString() ?? '';
    final meta = [
      _versionName(api['version']?.toString() ?? ''),
      api['author']?.toString() ?? '',
    ].where((e) => e.isNotEmpty).join(' · ');

    final isAudio = userApiKindOf(api) != 'music';
    final status = this.status;
    String? statusText;
    Color? statusColor;
    if (status != null && (active || isAudio)) {
      if (legacyTruthy(status.status)) {
        statusText = context.t('setting_basic_source_status_success');
        statusColor = theme.tokens.success;
      } else if (legacyJsonEqual(status.message, 'initing')) {
        statusText = context.t('setting_basic_source_status_initing');
        statusColor = theme.tokens.labelSecondary;
      } else {
        statusText = context.t('setting_basic_source_status_failed');
        statusColor = theme.tokens.destructive;
      }
    }
    return Semantics(
      selected: active,
      child: IosRow(
        title: name,
        // 音频源全部同时运行，没有选择：轻点打开管理菜单
        onTap: isAudio ? () => _manage(context, api) : (active ? null : () => setApiSource(id)),
        // 与「无线局域网」列表相同：当前使用的音乐源在行首打勾，其余留出同样宽度对齐
        leading: isAudio ? null : SizedBox(width: scaleSizeW(20), child: active ? Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(20), color: IosColors.tint(theme)) : null),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          MuseloText(name, size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1, fontWeight: active ? MuseloType.semibold : null),
          if (meta.isNotEmpty || statusText != null) ...[
            SizedBox(height: scaleSizeH(2)),
            Row(children: [
              if (statusText != null) ...[
                Container(
                  width: scaleSizeW(6),
                  height: scaleSizeW(6),
                  decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                ),
                SizedBox(width: scaleSizeW(4)),
                MuseloText(statusText, size: IosType.ptFootnote, color: statusColor),
                if (meta.isNotEmpty) MuseloText('  ·  ', size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme)),
              ],
              Flexible(child: MuseloText(meta, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), numberOfLines: 1)),
            ]),
          ],
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            button: true,
            label: '${context.t('setting_source_manage')} $name',
            excludeSemantics: true,
            child: MuseloTouchableOpacity(
              activeOpacity: 0.5,
              onPress: () => _manage(context, api),
              child: SizedBox.square(
                dimension: MuseloSize.touchTarget,
                child: Center(child: Icon(CupertinoIcons.info_circle, size: scaleSizeW(22), color: IosColors.tint(theme))),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 还没有任何音乐源（或音频源）：说明 + 「导入」「添加音乐仓库」等按钮。
class _EmptyCard extends StatelessWidget {
  final String kind;
  const _EmptyCard({required this.kind});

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
                color: theme.tokens.accentContainer,
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(icon * 0.26))),
              ),
              child: Icon(_kindIcon(kind), size: icon * 0.5, color: theme.tokens.accent),
            ),
            SizedBox(height: MuseloSpace.md),
            MuseloText(context.t(_kindKey(kind, 'setting_source_empty_title')), size: MuseloType.ptTitle3, fontWeight: MuseloType.semibold, color: theme.tokens.label, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.xs),
            MuseloText(context.t(_kindKey(kind, 'setting_source_empty_desc')), size: IosType.ptFootnote, color: theme.tokens.labelSecondary, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.lg),
            GlassPillButton(
              context.t(_kindKey(kind, 'setting_source_import')),
              primary: true,
              blur: false,
              icon: CupertinoIcons.plus,
              onPress: () => openUserApiImport(kind),
            ),
            SizedBox(height: MuseloSpace.sm),
            GlassPillButton(
              context.t('music_repo_add'),
              blur: false,
              icon: CupertinoIcons.cube_box,
              onPress: () => openMusicRepoAdd(kind),
            ),
            if (kind == 'music') ...[
              SizedBox(height: MuseloSpace.sm),
              GlassPillButton(
                context.t('music_repo_guide_rerun'),
                blur: false,
                icon: CupertinoIcons.wand_stars,
                onPress: openMusicRepoGuide,
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
