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
import '../../../../../../utils/music_sdk/api_source.dart' show apiSourceInfo;
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import 'music_repo_add_sheet.dart';

String _versionName(String version) => RegExp(r'^\d').hasMatch(version) ? 'v$version' : version;

void openUserApiImport() {
  navigations.pushUserApiImportScreen(commonState.componentIds[ComponentIds.home]);
}

/// 重新运行首次启动的设置引导（下载默认音乐仓库并挑选音乐源）。
void openMusicRepoGuide() {
  navigations.pushMusicRepoGuideScreen(commonState.componentIds[ComponentIds.home]);
}

/// 删除音乐源；删的是当前源时，退回第一个可用的内置源或剩下的第一个自定义源。
Future<void> _remove(BuildContext context, Map<String, dynamic> api) async {
  final id = api['id']?.toString() ?? '';
  final name = api['name']?.toString() ?? '';
  final r = await showIosAlert(
    context: context,
    title: i18n.t('user_api_remove_tip', {'name': name}),
    actions: [
      IosAlertAction(i18n.t('cancel'), cancel: true),
      IosAlertAction(i18n.t('setting_source_remove'), destructive: true),
    ],
  );
  if (r != 1) return;
  if (api['repo'] != null) excludeRepoSource(api);
  removeUserApi([id]).whenComplete(() {
    if (settingState.setting['common.apiSource'] != id) return;
    String? backApiId = apiSourceInfo.where((api) => api['disabled'] != true).firstOrNull?['id'] as String?;
    backApiId ??= state.list.firstOrNull?['id'] as String?;
    setApiSource(backApiId ?? '');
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
  final r = await showIosActionSheet(
    context: context,
    title: name,
    message: [meta, desc].where((e) => e.isNotEmpty).join('\n'),
    actions: [
      IosAlertAction(i18n.t('setting_source_view_script')),
      IosAlertAction(i18n.t(alert ? 'setting_source_update_alert_off' : 'setting_source_update_alert_on')),
      IosAlertAction(i18n.t('setting_source_remove'), destructive: true),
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

final _addRepoKey = GlobalKey<MusicRepoAddSheetState>();

void openMusicRepoAdd() => _addRepoKey.currentState?.show();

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
  } catch (e) {
    toast(i18n.t('music_repo_update_failed', {'message': e is MusicRepoException ? e.message : e.toString()}), 'long');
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

class Source extends StatelessWidget {
  const Source({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SettingValueBuilder<String?>(
      settingKey: 'common.apiSource',
      builder: (context, activeId) => UserApiListBuilder(
        builder: (context, list) => ValueListenableBuilder<List<Map<String, dynamic>>>(
          valueListenable: musicRepoList,
          builder: (context, repos, _) => ValueListenableBuilder<Set<String>>(
            valueListenable: musicRepoBusy,
            builder: (context, busy, _) {
              final repoIds = {for (final r in repos) r['id']};
              final manual = [for (final api in list) if (!repoIds.contains(api['repo'])) api];
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                MusicRepoAddSheet(key: _addRepoKey),
                if (list.isEmpty && repos.isEmpty)
                  const _EmptyCard()
                else
                  UserApiStatusBuilder(
                    builder: (context, status) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      if (manual.isNotEmpty)
                        IosSection(
                          header: context.t('setting_source_installed'),
                          footer: context.t('setting_source_footer'),
                          children: [
                            for (final api in manual)
                              _SourceRow(key: ValueKey(api['id']), api: api, active: api['id']?.toString() == activeId, status: status),
                          ],
                        ),
                      for (final repo in repos)
                        _RepoSection(
                          key: ValueKey(repo['id']),
                          repo: repo,
                          sources: [for (final api in list) if (api['repo'] == repo['id']) api],
                          activeId: activeId,
                          status: status,
                          busy: busy.contains(repo['id']),
                        ),
                      IosSection(children: [
                        IosRow(
                          title: context.t('setting_source_import'),
                          tinted: true,
                          leading: Icon(CupertinoIcons.plus_circle_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
                          onTap: openUserApiImport,
                        ),
                        IosRow(
                          title: context.t('music_repo_add'),
                          tinted: true,
                          leading: Icon(CupertinoIcons.cube_box_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
                          onTap: openMusicRepoAdd,
                        ),
                        IosRow(
                          title: context.t('music_repo_guide_rerun'),
                          tinted: true,
                          leading: Icon(CupertinoIcons.wand_stars, size: scaleSizeW(22), color: IosColors.tint(theme)),
                          onTap: openMusicRepoGuide,
                        ),
                      ]),
                    ]),
                  ),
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
  final List<Map<String, dynamic>> sources;
  final String? activeId;
  final UserApiStatus status;
  final bool busy;
  const _RepoSection({super.key, required this.repo, required this.sources, required this.activeId, required this.status, required this.busy});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final ref = refOf(repo);
    final commit = repo['commit']?.toString() ?? '';
    return IosSection(
      header: '${context.t('music_repo_header')} · ${ref.fullName}',
      footer: context.t('music_repo_footer', {
        'host': ref.host,
        'count': '${sources.length}',
        'time': _formatTime(repo['updatedAt']),
        'commit': commit.length > 7 ? commit.substring(0, 7) : commit,
      }),
      children: [
        for (final api in sources)
          _SourceRow(key: ValueKey(api['id']), api: api, active: api['id']?.toString() == activeId, status: status),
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

class _SourceRow extends StatelessWidget {
  final Map<String, dynamic> api;
  final bool active;
  final UserApiStatus status;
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

    String? statusText;
    Color? statusColor;
    if (active) {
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
        onTap: active ? null : () => setApiSource(id),
        // 与「无线局域网」列表相同：当前使用的源在行首打勾，其余留出同样宽度对齐
        leading: SizedBox(width: scaleSizeW(20), child: active ? Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(20), color: IosColors.tint(theme)) : null),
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

/// 还没有任何音乐源：说明 + 「导入音乐源」「添加音乐仓库」两个按钮。
class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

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
              child: Icon(CupertinoIcons.antenna_radiowaves_left_right, size: icon * 0.5, color: theme.tokens.accent),
            ),
            SizedBox(height: MuseloSpace.md),
            MuseloText(context.t('setting_source_empty_title'), size: MuseloType.ptTitle3, fontWeight: MuseloType.semibold, color: theme.tokens.label, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.xs),
            MuseloText(context.t('setting_source_empty_desc'), size: IosType.ptFootnote, color: theme.tokens.labelSecondary, textAlign: TextAlign.center),
            SizedBox(height: MuseloSpace.lg),
            GlassPillButton(
              context.t('setting_source_import'),
              primary: true,
              blur: false,
              icon: CupertinoIcons.plus,
              onPress: openUserApiImport,
            ),
            SizedBox(height: MuseloSpace.sm),
            GlassPillButton(
              context.t('music_repo_add'),
              blur: false,
              icon: CupertinoIcons.cube_box,
              onPress: openMusicRepoAdd,
            ),
            SizedBox(height: MuseloSpace.sm),
            GlassPillButton(
              context.t('music_repo_guide_rerun'),
              blur: false,
              icon: CupertinoIcons.wand_stars,
              onPress: openMusicRepoGuide,
            ),
          ]),
        ),
      ),
    );
  }
}
