import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart' show IosTileColor;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../core/api_source.dart';
import '../../core/equalizer/index.dart';
import '../../core/music_repo.dart';
import '../../core/theme.dart' as core_theme;
import '../../core/theme_engine/registry.dart';
import '../../core/user_api.dart' show importUserApi, reloadAudioSources, reloadPlatformSources, removeUserApi, setUserApiAllowShowUpdateAlert;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/hook.dart';
import '../../store/setting/state.dart';
import '../../store/user_api/index.dart' as user_api;
import '../../theme/themes/index.dart' show isEffectiveDark, slotThemeId;
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../utils/log.dart' as logger;
import '../../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../../utils/plugin_folders.dart' show PluginKind;
import '../../utils/request.dart';
import '../../utils/tools.dart';
import '../home/views/setting/settings/basic/music_repo_add_sheet.dart' show musicRepoErrorText;
import 'theme_actions.dart';

/// 「源管理」里的五类源。平台源、音乐源、音频源是自定义源脚本（user_api），主题与均衡器各有自己的脚本注册表；
/// 管理页对它们一视同仁：同样的分组、行样式与操作（导入、仓库、查看脚本、检查更新、删除、脚本文件夹）。
enum SourceKind {
  platform('platform', CupertinoIcons.square_grid_2x2_fill, IosTileColor.teal),
  music('music', CupertinoIcons.antenna_radiowaves_left_right, IosTileColor.green),
  audio('audio', CupertinoIcons.headphones, IosTileColor.indigo),
  theme('theme', CupertinoIcons.paintbrush_fill, IosTileColor.blue),
  equalizer('equalizer', CupertinoIcons.slider_horizontal_3, IosTileColor.pink);

  final String id;
  final IconData icon;
  final IosTileColor color;
  const SourceKind(this.id, this.icon, this.color);

  static SourceKind of(String? id) => values.firstWhere((k) => k.id == id, orElse: () => SourceKind.platform);

  /// 自定义源脚本（user_api）的三类。
  bool get isUserApi => this == platform || this == music || this == audio;

  PluginKind get pluginKind => switch (this) {
        platform => PluginKind.platform,
        music => PluginKind.music,
        audio => PluginKind.audio,
        theme => PluginKind.theme,
        equalizer => PluginKind.equalizer,
      };

  /// 完整名称（平台源、音乐源…），用于标题与提示。
  String name(BuildContext context) => context.t('source_name_$id');

  /// 分段控件上的短名。
  String shortName(BuildContext context) => context.t('source_short_kind_$id');
}

/// 行上的状态：圆点颜色 + 文字。
enum SourceStatusTone { success, pending, failed }

class SourceStatus {
  final String text;
  final SourceStatusTone tone;
  const SourceStatus(this.text, this.tone);
}

/// 管理页里的一项源（统一视图）。
class SourceItem {
  final String id;
  final String name;

  /// 版本 · 作者 · 来源。
  final String meta;
  final String? repoId;
  final bool builtin;

  /// 当前选用（音乐源、均衡器打勾）。
  final bool active;
  final SourceStatus? status;
  const SourceItem({
    required this.id,
    required this.name,
    this.meta = '',
    this.repoId,
    this.builtin = false,
    this.active = false,
    this.status,
  });
}

/// 操作表里的一项附加操作。
class SourceAction {
  final String label;
  final bool destructive;
  final Future<void> Function() run;
  const SourceAction(this.label, this.run, {this.destructive = false});
}

String _versionName(String? version) {
  final v = version ?? '';
  if (v.isEmpty) return '';
  return RegExp(r'^\d').hasMatch(v) ? 'v$v' : v;
}

String _join(Iterable<String?> parts) => parts.where((e) => e != null && e.isNotEmpty).join(' · ');

String? _hostOf(String? url) => url == null ? null : Uri.tryParse(url)?.host;

final _httpRxp = RegExp(r'^https?://\S+$');

/// 一类源的数据与操作。界面只通过它读写，所以五类源的管理页长得一样、用法一样。
abstract class SourceAdapter {
  final SourceKind kind;
  SourceAdapter(this.kind);

  static SourceAdapter of(SourceKind kind) => switch (kind) {
        SourceKind.theme => ThemeSourceAdapter(),
        SourceKind.equalizer => EqualizerSourceAdapter(),
        _ => UserApiSourceAdapter(kind),
      };

  /// 首次打开时的准备（载入注册表等）。
  Future<void> init() async {}

  /// 监听数据变化并重建 [child]。
  Widget listen(Widget Function(BuildContext context) child);

  List<SourceItem> get items;

  /// 能否在列表里轻点选用（音乐源、均衡器）。
  bool get selectable => false;
  Future<void> select(SourceItem item) async {}

  // ---- 导入：链接、剪贴板（链接或脚本正文）、文件；成功返回给用户的提示，失败抛异常

  Future<String> importUrl(String url);
  Future<String> importText(String text);

  /// 导入失败时给用户看的原因（原始错误已写日志）。
  String errorText(Object e) => i18n.t('source_manage_import_failed_tip');

  // ---- 仓库

  bool get supportsRepos => false;
  List<Map<String, dynamic>> get repos => const [];
  bool repoBusy(String id) => false;
  int repoCount(String id) => items.where((i) => i.repoId == id).length;

  /// 删除仓库会一并删掉的脚本数（音乐仓库含各类脚本）。
  int repoRemoveCount(String id) => musicRepoList.value.any((r) => r['id'] == id) ? repoScriptTotal(id) : repoCount(id);
  bool isOfficialRepo(Map<String, dynamic> repo) => false;

  /// 添加仓库（均衡器）；返回提示。自定义源的仓库由界面里带进度的「添加仓库」弹层处理。
  Future<String> addRepo(String url) async => throw UnimplementedError();
  Future<String> checkRepo(Map<String, dynamic> repo) async => throw UnimplementedError();
  Future<void> removeRepo(Map<String, dynamic> repo) async {}

  /// 官方仓库（没订阅时在「添加」里给出一键订阅）。
  String? get officialRepoUrl => null;
  bool get officialRepoSubscribed => true;

  // ---- 单项

  void viewScript(String componentId, SourceItem item);
  bool canCheckUpdate(SourceItem item) => false;

  /// 检查单项更新；返回提示文字。
  Future<String> checkUpdate(SourceItem item) async => throw UnimplementedError();
  bool canRemove(SourceItem item) => !item.builtin;

  /// 确认后删除；返回是否已删除。
  Future<bool> remove(BuildContext context, SourceItem item);

  /// 该类特有的操作（更新提醒、主题设置等），排在「查看脚本代码」之后。
  List<SourceAction> extraActions(BuildContext context, String componentId, SourceItem item) => const [];
}

// ======================================================================= 自定义源（平台源、音乐源、音频源）

class UserApiSourceAdapter extends SourceAdapter {
  UserApiSourceAdapter(super.kind);

  Map<String, user_api.UserApiStatus> _statuses = const {};
  user_api.UserApiStatus? _musicStatus;

  @override
  Widget listen(Widget Function(BuildContext context) child) => SettingValueBuilder<String?>(
        settingKey: 'common.apiSource',
        builder: (context, _) => user_api.UserApiListBuilder(
          builder: (context, _) => ValueListenableBuilder<List<Map<String, dynamic>>>(
            valueListenable: musicRepoList,
            builder: (context, _, _) => ValueListenableBuilder<Set<String>>(
              valueListenable: musicRepoBusy,
              builder: (context, _, _) => kind == SourceKind.music
                  ? user_api.UserApiStatusBuilder(builder: (context, status) {
                      _musicStatus = status;
                      return child(context);
                    })
                  : user_api.UserApiScriptStatusBuilder(
                      kind: kind.id,
                      builder: (context, statuses) {
                        _statuses = statuses;
                        return child(context);
                      },
                    ),
            ),
          ),
        ),
      );

  List<Map<String, dynamic>> get _apis => [for (final api in user_api.state.list) if (userApiKindOf(api) == kind.id) api];
  Map<String, dynamic>? _api(String id) => user_api.state.list.where((a) => a['id'] == id).firstOrNull;

  SourceStatus? _statusOf(user_api.UserApiStatus? s) {
    if (s == null) return null;
    if (legacyTruthy(s.status)) return SourceStatus(i18n.t('setting_basic_source_status_success'), SourceStatusTone.success);
    if (legacyJsonEqual(s.message, 'initing')) return SourceStatus(i18n.t('setting_basic_source_status_initing'), SourceStatusTone.pending);
    return SourceStatus(i18n.t('setting_basic_source_status_failed'), SourceStatusTone.failed);
  }

  @override
  List<SourceItem> get items {
    final activeId = settingState.setting['common.apiSource']?.toString();
    return [
      for (final api in _apis)
        () {
          final id = api['id']?.toString() ?? '';
          final active = kind == SourceKind.music && id == activeId;
          return SourceItem(
            id: id,
            name: api['name']?.toString() ?? '',
            meta: _join([_versionName(api['version']?.toString()), api['author']?.toString()]),
            repoId: api['repo']?.toString(),
            active: active,
            // 音乐源只有当前源在运行；平台源、音频源全部同时运行，各有状态
            status: kind == SourceKind.music ? (active ? _statusOf(_musicStatus) : null) : _statusOf(_statuses[id]),
          );
        }(),
    ];
  }

  @override
  bool get selectable => kind == SourceKind.music;

  @override
  Future<void> select(SourceItem item) async => setApiSource(item.id);

  /// 手动导入的源数量上限。
  void _checkRoom() {
    if (user_api.state.list.where((a) => a['repo'] == null).length > 20) throw SourceManageException(i18n.t('user_api_max_tip'));
  }

  @override
  Future<String> importUrl(String url) async {
    _checkRoom();
    final resp = await httpFetch(url.trim(), RequestOptions(timeout: 60000)).promise;
    if (!resp.ok) throw 'HTTP ${resp.statusCode} ${resp.statusMessage}'.trim();
    final body = resp.body;
    if (body == null) throw 'Empty response';
    return _import(body is String ? body : (resp.rawBody.isNotEmpty ? resp.rawBody : body.toString()));
  }

  @override
  Future<String> importText(String text) async {
    _checkRoom();
    if (_httpRxp.hasMatch(text.trim())) return importUrl(text);
    return _import(text);
  }

  /// 导入后：平台源、音频源与同类一起运行；音乐源在还没有可用的源时直接启用。
  Future<String> _import(String script) async {
    if (script.length > 9000000) throw SourceManageException(i18n.t('user_api_import_err_too_large'));
    final info = await importUserApi(script, kind: kind.id);
    switch (userApiKindOf(info)) {
      case 'audio':
        reloadAudioSources();
      case 'platform':
        reloadPlatformSources();
      default:
        final active = settingState.setting['common.apiSource'];
        final id = info['id'];
        if (id is String && !user_api.state.list.any((a) => a['id'] == active && a['id'] != id)) setApiSource(id);
    }
    return i18n.t('source_manage_import_success', {'name': info['name']?.toString() ?? ''});
  }

  @override
  String errorText(Object e) => e is SourceManageException ? e.message : i18n.t('user_api_import_failed_script');

  @override
  bool get supportsRepos => true;
  @override
  List<Map<String, dynamic>> get repos => musicRepoList.value;
  @override
  bool repoBusy(String id) => musicRepoBusy.value.contains(id);
  @override
  int repoCount(String id) => _apis.where((a) => a['repo'] == id).length;

  @override
  Future<String> checkRepo(Map<String, dynamic> repo) async {
    final name = refOf(repo).fullName;
    try {
      final sync = await updateMusicRepo(repo['id'] as String);
      if (sync == null || !sync.changed) return i18n.t('music_repo_up_to_date', {'name': name});
      return i18n.t('music_repo_updated', {
        'name': name,
        'added': '${sync.addedCount}',
        'updated': '${sync.updatedCount}',
        'removed': '${sync.removedCount}',
      });
    } catch (e) {
      throw SourceManageException(musicRepoErrorText(e));
    }
  }

  @override
  Future<void> removeRepo(Map<String, dynamic> repo) => removeMusicRepo(repo['id'] as String);

  @override
  void viewScript(String componentId, SourceItem item) => navigations.pushUserApiScriptViewScreen(componentId, item.id);

  @override
  Future<bool> remove(BuildContext context, SourceItem item) async {
    final api = _api(item.id);
    if (api == null) return false;
    final r = await showIosAlert(
      context: context,
      title: i18n.t('user_api_remove_tip', {'name': item.name}),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('source_manage_remove'), destructive: true),
      ],
    );
    if (r != 1) return false;
    if (api['repo'] != null) excludeRepoSource(api);
    final wasActive = settingState.setting['common.apiSource'] == item.id;
    try {
      await removeUserApi([item.id]);
    } finally {
      // 删的是当前音乐源时改选剩下的第一个；删平台源、音频源时重新加载其余的
      if (kind != SourceKind.music || wasActive) reconcileApiSources();
    }
    return true;
  }

  @override
  List<SourceAction> extraActions(BuildContext context, String componentId, SourceItem item) {
    final alert = _api(item.id)?['allowShowUpdateAlert'] == true;
    return [
      SourceAction(i18n.t(alert ? 'setting_source_update_alert_off' : 'setting_source_update_alert_on'),
          () async => setUserApiAllowShowUpdateAlert(item.id, !alert)),
    ];
  }
}

// ======================================================================= 主题

class ThemeSourceAdapter extends SourceAdapter {
  ThemeSourceAdapter() : super(SourceKind.theme);

  @override
  Future<void> init() => initThemeRegistry();

  @override
  Widget listen(Widget Function(BuildContext context) child) => ValueListenableBuilder<int>(
        valueListenable: themeRegistryRevision,
        builder: (context, _, _) => ValueListenableBuilder<List<Map<String, dynamic>>>(
          valueListenable: musicRepoList,
          builder: (context, _, _) => ValueListenableBuilder<Set<String>>(
            valueListenable: musicRepoBusy,
            builder: (context, _, _) => child(context),
          ),
        ),
      );

  @override
  List<SourceItem> get items {
    final inUse = {slotThemeId(false), slotThemeId(true)};
    return [
      for (final s in allThemeScripts)
        SourceItem(
          id: s.id,
          name: s.name,
          builtin: s.builtin,
          repoId: s.repo,
          meta: _join([
            _versionName(s.meta.version),
            s.meta.author,
            if (s.builtin)
              i18n.t('source_manage_builtin')
            else if (s.repo == null)
              _hostOf(s.sourceUrl) ?? i18n.t('source_manage_local'),
          ]),
          status: themeDescribeError(s) != null
              ? SourceStatus(i18n.t('source_manage_status_error'), SourceStatusTone.failed)
              : inUse.contains(s.id)
                  ? SourceStatus(i18n.t('source_manage_status_in_use'), SourceStatusTone.success)
                  : null,
        ),
    ];
  }

  @override
  Future<String> importUrl(String url) async {
    final s = await importThemeFromUrl(url.trim());
    await refreshThemeIfActive(s.id);
    return i18n.t('source_manage_import_success', {'name': s.name});
  }

  @override
  Future<String> importText(String text) async {
    final t = text.trim();
    final s = _httpRxp.hasMatch(t) ? await importThemeFromUrl(t) : await importThemeScript(text);
    await refreshThemeIfActive(s.id);
    return i18n.t('source_manage_import_success', {'name': s.name});
  }

  @override
  String errorText(Object e) => e is SourceManageException ? e.message : themeErrorReason(e);

  // 主题随音乐仓库（muselo-source 的 theme/ 文件夹）一起订阅与更新。
  @override
  bool get supportsRepos => true;
  @override
  List<Map<String, dynamic>> get repos => [
        for (final r in musicRepoList.value)
          if (repoThemeCount(r['id'] as String) > 0) r,
      ];
  @override
  bool repoBusy(String id) => musicRepoBusy.value.contains(id);
  @override
  int repoCount(String id) => repoThemeCount(id);
  @override
  bool isOfficialRepo(Map<String, dynamic> repo) => isOfficialMusicRepo(repo);
  @override
  String? get officialRepoUrl => defaultMusicRepoUrl;
  @override
  bool get officialRepoSubscribed => officialMusicRepoSubscribed;
  @override
  Future<String> addRepo(String url) => _addMusicRepoMessage(url);
  @override
  Future<String> checkRepo(Map<String, dynamic> repo) => _checkMusicRepoMessage(repo);
  @override
  Future<void> removeRepo(Map<String, dynamic> repo) => removeMusicRepo(repo['id'] as String);

  @override
  void viewScript(String componentId, SourceItem item) => navigations.pushThemeScriptViewScreen(componentId, item.id);

  @override
  bool canCheckUpdate(SourceItem item) => findThemeScript(item.id)?.sourceUrl != null;

  @override
  Future<String> checkUpdate(SourceItem item) async {
    try {
      final next = await updateThemeFromSource(item.id);
      if (next == null) return i18n.t('source_manage_update_latest');
      await refreshThemeIfActive(next.id);
      return i18n.t('source_manage_update_done', {'name': next.name});
    } catch (e) {
      throw SourceManageException(themeErrorReason(e, update: true));
    }
  }

  @override
  Future<bool> remove(BuildContext context, SourceItem item) async {
    final s = findThemeScript(item.id);
    return s != null && await confirmRemoveTheme(context, s);
  }

  @override
  List<SourceAction> extraActions(BuildContext context, String componentId, SourceItem item) => [
        SourceAction(i18n.t('appearance_theme_settings'), () async {
          final s = findThemeScript(item.id);
          if (s == null) return;
          final d = await describeTheme(s);
          final effective = isEffectiveDark();
          final dark = d == null || d.appearance == 'both' ? effective : d.appearance == 'dark';
          navigations.pushThemeConfigScreen(componentId, s.id, dark);
        }),
      ];
}

/// 删除或导入的主题正被使用时重新应用主题。
Future<void> refreshThemeIfActive(String id) async {
  if (slotThemeId(isEffectiveDark()) == id) await core_theme.refreshTheme();
}

// ======================================================================= 均衡器

class EqualizerSourceAdapter extends SourceAdapter {
  EqualizerSourceAdapter() : super(SourceKind.equalizer);

  @override
  Future<void> init() async {
    await initEqualizerRegistry();
    await describeEqualizers(allEqualizerScripts);
  }

  @override
  Widget listen(Widget Function(BuildContext context) child) => ValueListenableBuilder<int>(
        valueListenable: equalizerRegistryRevision,
        builder: (context, _, _) => ListenableBuilder(
          listenable: Listenable.merge([equalizerRepoList, musicRepoList, musicRepoBusy]),
          builder: (context, _) => ValueListenableBuilder<Set<String>>(
            valueListenable: equalizerRepoBusy,
            builder: (context, _, _) => SettingValueBuilder<dynamic>(
              settingKey: idSettingKey,
              builder: (context, _) => SettingValueBuilder<bool>(settingKey: enableSettingKey, builder: (context, _) => child(context)),
            ),
          ),
        ),
      );

  @override
  List<SourceItem> get items {
    final selected = equalizerEnabled ? selectedEqualizerScript?.id : null;
    return [
      for (final s in allEqualizerScripts)
        SourceItem(
          id: s.id,
          name: s.name,
          builtin: s.builtin,
          repoId: s.repo,
          active: s.id == selected,
          meta: _join([
            _versionName(s.meta.version),
            s.meta.author,
            if (s.builtin)
              i18n.t('source_manage_builtin')
            else if (s.repo == null)
              _hostOf(s.sourceUrl) ?? i18n.t('source_manage_local'),
          ]),
          status: equalizerDescribeError(s) != null ? SourceStatus(i18n.t('source_manage_status_error'), SourceStatusTone.failed) : null,
        ),
    ];
  }

  @override
  bool get selectable => true;

  @override
  Future<void> select(SourceItem item) async {
    if (item.status?.tone == SourceStatusTone.failed) return;
    selectEqualizer(item.id);
  }

  @override
  Future<String> importUrl(String url) async {
    final u = url.trim();
    // 链接不是单个脚本时按仓库订阅
    if (!RegExp(r'\.js(\?.*)?$', caseSensitive: false).hasMatch(u)) return addRepo(u);
    final s = await importEqualizerFromUrl(u);
    await describeEqualizers([s]);
    return i18n.t('source_manage_import_success', {'name': s.name});
  }

  @override
  Future<String> importText(String text) async {
    final t = text.trim();
    if (_httpRxp.hasMatch(t)) return importUrl(t);
    final s = await importEqualizerScript(text);
    await describeEqualizers([s]);
    return i18n.t('source_manage_import_success', {'name': s.name});
  }

  @override
  String errorText(Object e) => e is EqualizerException && !e.message.contains('\n') && e.message.length < 80
      ? e.message
      : i18n.t('source_manage_import_failed_tip');

  @override
  bool get supportsRepos => true;
  /// 提供均衡器的音乐仓库（muselo-source 的 equalizer/ 文件夹）与旧版单独订阅的均衡器仓库。
  @override
  List<Map<String, dynamic>> get repos => [
        for (final r in musicRepoList.value)
          if (repoEqualizerCount(r['id'] as String) > 0) r,
        ...equalizerRepoList.value,
      ];
  bool _isMusicRepo(Map<String, dynamic> repo) => musicRepoList.value.any((r) => r['id'] == repo['id']);
  @override
  bool repoBusy(String id) => equalizerRepoBusy.value.contains(id) || musicRepoBusy.value.contains(id);
  @override
  int repoCount(String id) => equalizerRepoScriptCount(id);
  @override
  bool isOfficialRepo(Map<String, dynamic> repo) => isOfficialEqualizerRepo(repo);
  @override
  String? get officialRepoUrl => defaultMusicRepoUrl;
  @override
  bool get officialRepoSubscribed => officialMusicRepoSubscribed;

  /// 官方 muselo-source 作为音乐仓库订阅（一并带来各类源）；其他地址按旧版均衡器仓库订阅。
  @override
  Future<String> addRepo(String url) async {
    final ref = parseRepoUrl(url.trim());
    final official = ref != null && ref.url.toLowerCase() == parseRepoUrl(defaultMusicRepoUrl)!.url.toLowerCase();
    if (official) {
      final msg = await _addMusicRepoMessage(url);
      await describeEqualizers(allEqualizerScripts);
      return msg;
    }
    final r = await addEqualizerRepo(url.trim());
    await describeEqualizers(allEqualizerScripts);
    return i18n.t('equalizer_subscribe_success', {'count': r.added.length});
  }

  @override
  Future<String> checkRepo(Map<String, dynamic> repo) async {
    if (_isMusicRepo(repo)) {
      final msg = await _checkMusicRepoMessage(repo);
      await describeEqualizers(allEqualizerScripts);
      return msg;
    }
    final r = await updateEqualizerRepo(repo['id'] as String);
    if (r == null || !r.changed) return i18n.t('music_repo_up_to_date', {'name': refOf(repo).fullName});
    await describeEqualizers(allEqualizerScripts);
    await applyEqualizer();
    return i18n.t('music_repo_updated', {
      'name': refOf(repo).fullName,
      'added': '${r.added.length}',
      'updated': '${r.updated.length}',
      'removed': '${r.removed.length}',
    });
  }

  @override
  Future<void> removeRepo(Map<String, dynamic> repo) async {
    if (_isMusicRepo(repo)) return removeMusicRepo(repo['id'] as String);
    final removed = await removeEqualizerRepo(repo['id'] as String);
    if (removed.contains(settingState.setting[idSettingKey])) await applyEqualizer();
  }

  @override
  void viewScript(String componentId, SourceItem item) => navigations.pushEqualizerScriptViewScreen(componentId, item.id);

  @override
  bool canCheckUpdate(SourceItem item) => findEqualizerScript(item.id)?.sourceUrl != null;

  @override
  Future<String> checkUpdate(SourceItem item) async {
    final next = await updateEqualizerFromSource(item.id);
    if (next == null) return i18n.t('source_manage_update_latest');
    await describeEqualizers([next]);
    if (selectedEqualizerScript?.id == next.id) await applyEqualizer();
    return i18n.t('source_manage_update_done', {'name': next.name});
  }

  /// 仓库里的均衡器随仓库同步，单独删除下次更新又会回来：改为取消订阅仓库。
  @override
  bool canRemove(SourceItem item) => !item.builtin && item.repoId == null;

  @override
  Future<bool> remove(BuildContext context, SourceItem item) async {
    final ok = await showIosAlert(
      context: context,
      title: i18n.t('source_manage_remove_title', {'name': item.name}),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('source_manage_remove'), destructive: true),
      ],
    );
    if (ok != 1) return false;
    await removeEqualizerScripts([item.id]);
    await applyEqualizer();
    return true;
  }
}

/// 订阅音乐仓库（主题、均衡器页里的「添加仓库」）；返回提示，失败抛 [SourceManageException]。
Future<String> _addMusicRepoMessage(String url) async {
  try {
    final r = await addMusicRepo(url.trim());
    return i18n.t('music_repo_add_success', {'count': '${r.sync.addedCount}'});
  } catch (e) {
    throw SourceManageException(musicRepoErrorText(e));
  }
}

Future<String> _checkMusicRepoMessage(Map<String, dynamic> repo) async {
  final name = refOf(repo).fullName;
  try {
    final sync = await updateMusicRepo(repo['id'] as String);
    if (sync == null || !sync.changed) return i18n.t('music_repo_up_to_date', {'name': name});
    return i18n.t('music_repo_updated', {
      'name': name,
      'added': '${sync.addedCount}',
      'updated': '${sync.updatedCount}',
      'removed': '${sync.removedCount}',
    });
  } catch (e) {
    throw SourceManageException(musicRepoErrorText(e));
  }
}

/// 可以直接展示给用户的失败原因。
class SourceManageException implements Exception {
  final String message;
  SourceManageException(this.message);
  @override
  String toString() => message;
}

/// 复制仓库地址。
Future<void> copyRepoUrl(Map<String, dynamic> repo) async {
  await Clipboard.setData(ClipboardData(text: '${refOf(repo).url}.git'));
  toast(i18n.t('music_repo_url_copied'));
}

void logSourceError(String what, Object e, [StackTrace? stack]) => logger.log.error('source manage: $what: $e${stack == null ? '' : '\n$stack'}');
