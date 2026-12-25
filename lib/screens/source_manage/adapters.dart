import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart' show IosTileColor;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../core/api_source.dart';
import '../../core/equalizer/index.dart';
import '../../core/source_repo.dart';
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
import 'theme_actions.dart';

/// 「源管理」中的五类源。
///
/// 平台源、音乐源、音频源都是自定义源脚本（user_api），主题与均衡器各有自己的脚本注册表。
/// 管理页对五类一视同仁：相同的分组、行样式与操作（导入、仓库、查看脚本、检查更新、删除、脚本文件夹）。
/// 仓库只有「源仓库」一种（core/source_repo.dart），每个分类只列出提供了本类脚本的仓库。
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

  /// 是否属于自定义源脚本（user_api）的三类之一。
  bool get isUserApi => this == platform || this == music || this == audio;

  PluginKind get pluginKind => switch (this) {
        platform => PluginKind.platform,
        music => PluginKind.music,
        audio => PluginKind.audio,
        theme => PluginKind.theme,
        equalizer => PluginKind.equalizer,
      };

  /// 完整名称（如「平台源」），用于标题与提示。
  String name(BuildContext context) => context.t('source_name_$id');

  /// 分段控件上显示的短名。
  String shortName(BuildContext context) => context.t('source_short_kind_$id');
}

/// 状态圆点的色调。
enum SourceStatusTone { success, pending, failed }

/// 源行上显示的运行状态：圆点色调加文字。
class SourceStatus {
  final String text;
  final SourceStatusTone tone;
  const SourceStatus(this.text, this.tone);
}

/// 管理页中的一项源，是五类源统一后的视图模型。
class SourceItem {
  final String id;
  final String name;

  /// 副标题，形如「版本 · 作者 · 来源」。
  final String meta;
  final String? repoId;
  final bool builtin;

  /// 是否为当前选用项（音乐源、均衡器在行尾打勾）。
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

/// 源操作表中的一项附加操作。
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

/// 一类源的数据与操作适配器。界面只通过它读写数据，因此五类源的管理页外观与用法完全一致。
///
/// 导入方法成功时返回给用户的提示文字，失败时抛出异常；[SourceManageException] 的消息可直接展示。
abstract class SourceAdapter {
  final SourceKind kind;
  SourceAdapter(this.kind);

  static SourceAdapter of(SourceKind kind) => switch (kind) {
        SourceKind.theme => ThemeSourceAdapter(),
        SourceKind.equalizer => EqualizerSourceAdapter(),
        _ => UserApiSourceAdapter(kind),
      };

  /// 首次打开时的准备工作（例如载入脚本注册表）。
  Future<void> init() async {}

  /// 在源仓库列表、仓库忙碌状态或本类数据变化时重建 [child]。
  Widget listen(Widget Function(BuildContext context) child) => ListenableBuilder(
        listenable: Listenable.merge([sourceRepoList, sourceRepoBusy]),
        builder: (context, _) => listenKind(child),
      );

  /// 只监听本类自身的数据变化，由子类实现。
  Widget listenKind(Widget Function(BuildContext context) child);

  List<SourceItem> get items;

  /// 能否在列表中轻点选用（音乐源、均衡器）。
  bool get selectable => false;
  Future<void> select(SourceItem item) async {}

  // ---- 导入：来源可以是链接、剪贴板（链接或脚本正文）或文件。

  /// 从链接下载并导入脚本。
  Future<String> importUrl(String url);

  /// 导入文本：整段是 http(s) 链接时按链接导入，否则视为脚本正文。
  Future<String> importText(String text);

  /// 导入失败时展示给用户的原因（原始错误由调用方写日志）。
  String errorText(Object e) => i18n.t('source_manage_import_failed_tip');

  // ---- 仓库。添加仓库由界面中带进度的「添加源仓库」弹层处理，不在适配器里。

  /// 在本类中展示的源仓库：提供了本类脚本的仓库，以及已经没有任何脚本的仓库（仍需能管理、删除）。
  List<Map<String, dynamic>> get repos => [
        for (final r in sourceRepoList.value)
          if (repoCount(r['id'] as String) > 0 || repoScriptTotal(r['id'] as String) == 0) r,
      ];
  bool repoBusy(String id) => sourceRepoBusy.value.contains(id);
  int repoCount(String id) => repoKindCounts(id)[kind.id] ?? 0;

  /// 删除该仓库时会一并删除的脚本数（各类合计）。
  int repoRemoveCount(String id) => repoScriptTotal(id);
  bool isOfficialRepo(Map<String, dynamic> repo) => isOfficialSourceRepo(repo);

  /// 仓库新增、更新或删除之后本类需要执行的处理（例如重新套用均衡器）。
  Future<void> afterRepoSync() async {}

  /// 立即同步仓库，返回同步结果提示；失败时抛出可展示的 [SourceManageException]。
  Future<String> checkRepo(Map<String, dynamic> repo) async {
    final RepoSyncResult? sync;
    try {
      sync = await updateSourceRepo(repo['id'] as String);
    } catch (e) {
      throw SourceManageException(sourceRepoErrorText(e));
    }
    await afterRepoSync();
    return repoSyncMessage(repo, sync);
  }

  Future<void> removeRepo(Map<String, dynamic> repo) async {
    await removeSourceRepo(repo['id'] as String);
    await afterRepoSync();
  }

  /// 脚本所属仓库是否仍存在。仓库记录已不在的脚本按手动导入处理，可以单独删除。
  bool fromRepo(String? repoId) => sourceRepoOf(repoId) != null;

  // ---- 单项操作

  /// 打开脚本源码查看页。
  void viewScript(String componentId, SourceItem item);
  bool canCheckUpdate(SourceItem item) => false;

  /// 检查并应用单项更新，返回提示文字；仅在 [canCheckUpdate] 为 true 时调用。
  Future<String> checkUpdate(SourceItem item) async => throw UnimplementedError();
  bool canRemove(SourceItem item) => !item.builtin;

  /// 弹窗确认后删除，返回是否确实删除。
  Future<bool> remove(BuildContext context, SourceItem item);

  /// 本类特有的操作（更新提醒、主题设置等），在操作表中排在「查看脚本代码」之后。
  List<SourceAction> extraActions(BuildContext context, String componentId, SourceItem item) => const [];
}

// ======================================================================= 自定义源（平台源、音乐源、音频源）

/// 自定义源脚本（user_api）三类的适配器，按 [SourceKind] 过滤 user_api 列表。
class UserApiSourceAdapter extends SourceAdapter {
  UserApiSourceAdapter(super.kind);

  Map<String, user_api.UserApiStatus> _statuses = const {};
  user_api.UserApiStatus? _musicStatus;

  @override
  Widget listenKind(Widget Function(BuildContext context) child) => SettingValueBuilder<String?>(
        settingKey: 'common.apiSource',
        builder: (context, _) => user_api.UserApiListBuilder(
          builder: (context, _) => kind == SourceKind.music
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
            // 音乐源同一时间只运行当前选用的那个；平台源、音频源全部同时运行，各自有状态。
            status: kind == SourceKind.music ? (active ? _statusOf(_musicStatus) : null) : _statusOf(_statuses[id]),
          );
        }(),
    ];
  }

  @override
  bool get selectable => kind == SourceKind.music;

  @override
  Future<void> select(SourceItem item) async => setApiSource(item.id);

  /// 限制手动导入（不属于仓库）的源数量，超过 20 个时拒绝继续导入。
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

  /// 导入脚本（上限约 9MB）。平台源、音频源导入后重新加载同类全部脚本；
  /// 音乐源在当前没有其他可用音乐源时直接启用新导入的。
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
    // 仓库里的源被单独删除后要记入排除名单，否则下次仓库更新又会导入回来。
    if (api['repo'] != null) excludeRepoSource(api);
    final wasActive = settingState.setting['common.apiSource'] == item.id;
    try {
      await removeUserApi([item.id]);
    } finally {
      // 删除当前音乐源时改选剩下的源；删除平台源、音频源时重新加载其余的。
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

/// 主题脚本的适配器。正被浅色或深色槽位使用的主题标记为「使用中」。
class ThemeSourceAdapter extends SourceAdapter {
  ThemeSourceAdapter() : super(SourceKind.theme);

  @override
  Future<void> init() => initThemeRegistry();

  @override
  Widget listenKind(Widget Function(BuildContext context) child) => ValueListenableBuilder<int>(
        valueListenable: themeRegistryRevision,
        builder: (context, _, _) => child(context),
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
            else if (!fromRepo(s.repo))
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

/// 若 [id] 正是当前外观所用的主题，则重新应用主题（用于导入、更新后刷新）。
Future<void> refreshThemeIfActive(String id) async {
  if (slotThemeId(isEffectiveDark()) == id) await core_theme.refreshTheme();
}

// ======================================================================= 均衡器

/// 均衡器脚本的适配器。均衡器开启时当前选用的脚本打勾；描述失败的脚本不可选用。
class EqualizerSourceAdapter extends SourceAdapter {
  EqualizerSourceAdapter() : super(SourceKind.equalizer);

  @override
  Future<void> init() async {
    await initEqualizerRegistry();
    await describeEqualizers(allEqualizerScripts);
  }

  @override
  Widget listenKind(Widget Function(BuildContext context) child) => ValueListenableBuilder<int>(
        valueListenable: equalizerRegistryRevision,
        builder: (context, _, _) => SettingValueBuilder<dynamic>(
          settingKey: idSettingKey,
          builder: (context, _) => SettingValueBuilder<bool>(settingKey: enableSettingKey, builder: (context, _) => child(context)),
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
            else if (!fromRepo(s.repo))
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
    final s = await importEqualizerFromUrl(url.trim());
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
  // 只展示简短的单行均衡器错误，长错误或堆栈退回通用提示。
  String errorText(Object e) => e is EqualizerException && !e.message.contains('\n') && e.message.length < 80
      ? e.message
      : i18n.t('source_manage_import_failed_tip');

  /// 仓库同步可能修改或删除正在使用的均衡器，因此需要重新套用。
  @override
  Future<void> afterRepoSync() => applyEqualizer();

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

  /// 仓库中的均衡器随仓库同步，单独删除后下次更新又会回来，所以只允许删除整个仓库。
  @override
  bool canRemove(SourceItem item) => !item.builtin && !fromRepo(item.repoId);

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

/// 消息可以直接展示给用户的失败异常。
class SourceManageException implements Exception {
  final String message;
  SourceManageException(this.message);
  @override
  String toString() => message;
}

/// 复制仓库的 git 地址（带 .git 后缀）并提示。
Future<void> copyRepoUrl(Map<String, dynamic> repo) async {
  await Clipboard.setData(ClipboardData(text: '${refOf(repo).url}.git'));
  toast(i18n.t('source_repo_url_copied'));
}

/// 把源管理操作的失败写入错误日志；界面只展示友好原因。
void logSourceError(String what, Object e, [StackTrace? stack]) => logger.log.error('source manage: $what: $e${stack == null ? '' : '\n$stack'}');
