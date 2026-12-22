import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../config/global_data.dart';
import 'settings/about.dart';
import 'settings/basic/index.dart';
import 'settings/list/index.dart';
import 'settings/lyric_desktop/index.dart';
import 'settings/local_music/index.dart';
import 'settings/other/index.dart';
import 'settings/player/index.dart';
import 'settings/services.dart';
import 'settings/sources.dart';
import '../../../source_manage/adapters.dart' show SourceKind;
import 'settings/sync/index.dart';
import 'settings/version.dart';

// ignore: constant_identifier_names
const SETTING_SCREENS = [
  'appearance',
  'basic',
  'list',
  'sources',
  'player',
  'lyric_desktop',
  'local',
  'services',
  'other',
  'version',
  'about',
];

/// 设置二级页 id（[SETTING_SCREENS] 中的值）。
typedef SettingScreenIds = String;

Widget buildSettingScreen(SettingScreenIds id) {
  switch (id) {
    case 'appearance':
      return const Appearance();
    // 旧的平台源 / 音乐源 / 音频源页并入「源管理」，旧 id 打开时预选对应种类
    case 'sources':
      return const Sources();
    case 'platform_source':
      return const Sources(initial: SourceKind.platform);
    case 'source':
      return const Sources(initial: SourceKind.music);
    case 'audio_source':
      return const Sources(initial: SourceKind.audio);
    case 'player':
      return const Player();
    case 'lyric_desktop':
      return const LyricDesktop();
    // 旧 id 指向合并后的页面：搜索并入「搜索与列表」，网盘 / 网络存储 / 媒体服务器并入「已连接的服务」，备份并入「存储空间」
    case 'list':
    case 'search':
      return const List();
    case 'sync':
      return const Sync();
    case 'local':
      return const LocalMusic();
    case 'services':
    case 'cloud':
    case 'network':
    case 'media':
      return const Services();
    case 'other':
    case 'backup':
      return const Other();
    case 'version':
      return const Version();
    case 'about':
      return const About();
    case 'basic':
    default:
      return const Basic();
  }
}

class Main extends StatefulWidget {
  const Main({super.key});
  @override
  State<Main> createState() => MainState();
}

class MainState extends State<Main> {
  String _id = muselo.settingActiveId;

  /// 横屏左侧导航切换二级页：隔两帧再换内容。
  void setActiveId(SettingScreenIds id) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        if (!mounted) return;
        setState(() => _id = id);
      });
      SchedulerBinding.instance.scheduleFrame();
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: ValueKey(_id), child: buildSettingScreen(_id));
}
