import 'package:flutter/widgets.dart';

import '../screens/cloud_drive/add_screen.dart';
import '../screens/cloud_drive/browser_screen.dart';
import '../screens/cloud_drive/login_screen.dart';
import '../screens/comment/index.dart';
import '../screens/downloads/index.dart';
import '../screens/local_music/index.dart';
import '../screens/home/index.dart';
import '../screens/play_detail/index.dart';
import '../screens/songlist_detail/index.dart';
import '../screens/user_api_import/index.dart';
import '../screens/user_api_doc/index.dart';
import '../screens/theme_config/index.dart';
import '../screens/theme_script_view/index.dart';
import '../screens/user_api_script_view/index.dart';
import '../screens/source_manage/adapters.dart' show SourceKind;
import '../screens/source_manage/index.dart';
import '../screens/theme_script_view/equalizer_script_view.dart';
import '../screens/equalizer/index.dart';
import '../screens/theme_script_doc/index.dart';
import '../screens/source_repo_guide/index.dart';
import '../screens/log_viewer/index.dart';
import '../screens/license/index.dart';
import 'components/sync_mode_modal.dart';
import 'components/version_modal.dart';
import 'screen_names.dart';

/// componentId：每个页面实例的唯一 id（对应 RN Navigation 的 componentId），由 navigation.dart 生成
typedef ScreenBuilder =
    Widget Function(String componentId, Map<String, dynamic> props);

final Map<String, ScreenBuilder> screens = {
  homeScreen: (id, props) => Home(componentId: id),
  playDetailScreen: (id, props) => PlayDetail(componentId: id),
  songlistDetailScreen: (id, props) => SonglistDetail(
    componentId: id,
    info: Map<String, dynamic>.from(props['info'] as Map),
  ),
  commentScreen: (id, props) => Comment(
    componentId: id,
    musicInfo: props['musicInfo'] == null
        ? null
        : Map<String, dynamic>.from(props['musicInfo'] as Map),
  ),
  versionModal: (id, props) => VersionModal(componentId: id),
  syncModeModal: (id, props) => SyncModeModal(componentId: id),
  userApiImportScreen: (id, props) => UserApiImport(componentId: id),
  userApiDocScreen: (id, props) => UserApiDoc(componentId: id),
  themeConfigScreen: (id, props) => ThemeConfig(componentId: id, themeId: props['themeId'] as String, dark: props['dark'] == true),
  themeScriptViewScreen: (id, props) => ThemeScriptView(componentId: id, themeId: props['themeId'] as String),
  userApiScriptViewScreen: (id, props) => UserApiScriptView(componentId: id, apiId: props['apiId'] as String),
  sourceManageScreen: (id, props) => SourceManageScreen(componentId: id, kind: SourceKind.of(props['kind'] as String?)),
  equalizerScriptViewScreen: (id, props) => EqualizerScriptView(componentId: id, equalizerId: props['id'] as String),
  equalizerScreen: (id, props) => EqualizerScreen(componentId: id),
  themeScriptDocScreen: (id, props) => ThemeScriptDoc(componentId: id),
  logViewerScreen: (id, props) => LogViewer(componentId: id),
  licenseScreen: (id, props) => LicenseScreen(componentId: id),
  sourceRepoGuideScreen: (id, props) => SourceRepoGuide(componentId: id),
  cloudAddScreen: (id, props) => CloudAdd(componentId: id),
  downloadsScreen: (id, props) => DownloadsScreen(componentId: id, initialTab: props['tab'] as String?),
  localMusicScreen: (id, props) => LocalMusicScreen(componentId: id, folderPath: props['folderPath'] as String?),
  cloudLoginScreen: (id, props) => CloudLogin(componentId: id, providerId: props['providerId'] as String),
  cloudBrowserScreen: (id, props) => CloudBrowser(
        componentId: id,
        accountId: props['accountId'] as String,
        folderId: props['folderId'] as String?,
        folderName: props['folderName'] as String?,
      ),
};

bool _registered = false;
void registerScreens() {
  if (_registered) return;
  _registered = true;
  // ignore: avoid_print
  print('All screens have been registered...');
}
