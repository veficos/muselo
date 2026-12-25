import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import 'play_queue_sheet.dart';

import '../../../components/desktop_lyric_enable.dart';
import '../../../components/ios/ios_pull_down_menu.dart';
import '../../../components/music_add_modal/index.dart';
import '../../../components/timeout_exit_edit_modal.dart';
import '../../../config/constant.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../core/common.dart';
import '../../../core/desktop_lyric.dart';
import '../../../core/equalizer/index.dart' as eq;
import '../../../core/theme_engine/registry.dart' show localizedText;
import '../../../lang/i18n.dart';
import '../../../navigation/navigation.dart' as navigations;
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/hook.dart';
import '../../../store/setting/state.dart';
import '../../../utils/tools.dart';

/// 由横屏 / 竖屏布局各自提供的按钮外观构造器；本文件中的功能按钮只负责行为，外观交给它。
typedef PlayDetailBtnBuilder = Widget Function({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress});

String _playModeIcon(String? togglePlayMethod) => switch (togglePlayMethod) {
      MusicToggleMode.listLoop => 'list-loop',
      MusicToggleMode.random => 'list-random',
      MusicToggleMode.shuffle => 'list-shuffle',
      MusicToggleMode.list => 'list-order',
      MusicToggleMode.singleLoop => 'single-loop',
      _ => 'single',
    };

/// 按 [musicToggleModeList] 的顺序切到下一种播放模式，写入设置并 toast 新模式名。
void _toggleNextPlayMode(String? togglePlayMethod) {
  var index = musicToggleModeList.indexOf(togglePlayMethod ?? '');
  if (++index >= musicToggleModeList.length) index = 0;
  final mode = musicToggleModeList[index];
  updateSetting({'player.togglePlayMethod': mode});
  final modeName = switch (mode) {
    MusicToggleMode.listLoop => 'play_list_loop',
    MusicToggleMode.random => 'play_list_random',
    MusicToggleMode.shuffle => 'play_list_shuffle_tip',
    MusicToggleMode.list => 'play_list_order',
    MusicToggleMode.singleLoop => 'play_single_loop',
    _ => 'play_single',
  };
  toast(i18n.t(modeName));
}

/// 播放模式按钮：图标随 `player.togglePlayMethod` 变化，轻点循环切换。
class PlayModeBtn extends StatelessWidget {
  final PlayDetailBtnBuilder btn;
  const PlayModeBtn({super.key, required this.btn});
  @override
  Widget build(BuildContext context) => SettingValueBuilder<String?>(
        settingKey: 'player.togglePlayMethod',
        builder: (context, togglePlayMethod) => btn(icon: _playModeIcon(togglePlayMethod), onPress: () => _toggleNextPlayMode(togglePlayMethod)),
      );
}

/// 「添加到歌单」按钮：为正在播放的歌曲打开 [MusicAddModal]。
class MusicAddBtn extends StatefulWidget {
  final PlayDetailBtnBuilder btn;
  const MusicAddBtn({super.key, required this.btn});
  @override
  State<MusicAddBtn> createState() => _MusicAddBtnState();
}

class _MusicAddBtnState extends State<MusicAddBtn> {
  final _musicAddModalKey = GlobalKey<MusicAddModalState>();

  void _handleShowMusicAddModal() {
    final musicInfo = playerState.playMusicInfo['musicInfo'] as Map<String, dynamic>?;
    if (musicInfo == null) return;
    // 带 progress 字段的是下载列表条目，真正的歌曲信息在 metadata.musicInfo 里。
    _musicAddModalKey.currentState?.show(MusicAddSelectInfo(
      musicInfo: musicInfo.containsKey('progress') ? (musicInfo['metadata'] as Map)['musicInfo'] as Map<String, dynamic> : musicInfo,
      isMove: false,
      listId: playerState.playMusicInfo['listId'],
    ));
  }

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        widget.btn(icon: 'add-music', onPress: _handleShowMusicAddModal),
        MusicAddModal(key: _musicAddModalKey),
      ]);
}

/// 播放队列按钮：打开 [PlayQueueSheet]，查看当前列表与「稍后播放」并可切歌。
class PlayQueueBtn extends StatefulWidget {
  final PlayDetailBtnBuilder btn;
  const PlayQueueBtn({super.key, required this.btn});
  @override
  State<PlayQueueBtn> createState() => _PlayQueueBtnState();
}

class _PlayQueueBtnState extends State<PlayQueueBtn> {
  final _sheetKey = GlobalKey<PlayQueueSheetState>();

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        widget.btn(icon: 'play-queue', onPress: () => _sheetKey.currentState?.show()),
        PlayQueueSheet(key: _sheetKey),
      ]);
}

/// 定时停止播放按钮：计时进行中用 [activeColor] 着色，轻点打开定时设置弹窗。
class TimeoutExitBtn extends StatefulWidget {
  final PlayDetailBtnBuilder btn;
  final Color activeColor;
  final Color color;
  const TimeoutExitBtn({super.key, required this.btn, required this.activeColor, required this.color});
  @override
  State<TimeoutExitBtn> createState() => _TimeoutExitBtnState();
}

class _TimeoutExitBtnState extends State<TimeoutExitBtn> {
  final _modalKey = GlobalKey<TimeoutExitEditModalState>();

  @override
  Widget build(BuildContext context) => TimeInfoBuilder(
        builder: (context, timeInfo) => Stack(clipBehavior: Clip.none, children: [
          widget.btn(icon: 'music_time', color: timeInfo.active ? widget.activeColor : widget.color, onPress: () => _modalKey.currentState?.show()),
          TimeoutExitEditModal(key: _modalKey, timeInfo: timeInfo),
        ]),
      );
}

/// 桌面歌词按钮：轻点开关桌面歌词，长按切换歌词窗口锁定。
class DesktopLyricBtn extends StatefulWidget {
  final PlayDetailBtnBuilder btn;
  const DesktopLyricBtn({super.key, required this.btn});
  @override
  State<DesktopLyricBtn> createState() => _DesktopLyricBtnState();
}

class _DesktopLyricBtnState extends State<DesktopLyricBtn> {
  final _desktopLyricEnableKey = GlobalKey<DesktopLyricEnableState>();

  // 先让原生窗口完成锁定切换，成功后再写设置，避免设置与窗口状态不一致。
  void _updateLock() {
    final isLock = !legacyTruthy(settingState.setting['desktopLyric.isLock']);
    toggleDesktopLyricLock(isLock).then((_) {
      updateSetting({'desktopLyric.isLock': isLock});
    });
  }

  @override
  Widget build(BuildContext context) => SettingValueBuilder<bool>(
        settingKey: 'desktopLyric.enable',
        builder: (context, enabledLyric) => Stack(clipBehavior: Clip.none, children: [
          widget.btn(
            icon: enabledLyric ? 'lyric-on' : 'lyric-off',
            onPress: () => _desktopLyricEnableKey.currentState?.setEnabled(!enabledLyric),
            onLongPress: _updateLock,
          ),
          DesktopLyricEnable(key: _desktopLyricEnableKey),
        ]),
      );
}

/// 评论按钮：打开正在播放歌曲的评论页。
class CommentBtn extends StatelessWidget {
  final PlayDetailBtnBuilder btn;
  const CommentBtn({super.key, required this.btn});
  @override
  Widget build(BuildContext context) => btn(
        icon: 'comment',
        onPress: () => navigations.pushCommentScreen(commonState.componentIds[ComponentIds.playDetail]),
      );
}

/// 监听均衡器开关设置并把开关状态交给 [builder]，按钮行据此决定是否放入 [EqualizerBtn]。
class EqualizerVisibility extends StatelessWidget {
  final Widget Function(BuildContext context, bool enabled) builder;
  const EqualizerVisibility({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => SettingValueBuilder<bool>(settingKey: eq.enableSettingKey, builder: builder);
}

const _eqOff = '@off';
const _eqOpen = '@open';

/// 弹出均衡器下拉菜单并执行所选操作。
///
/// 分组依次为：切换均衡器脚本（当前项打勾）、套用当前脚本的预设（当前预设打勾，脚本无预设时不显示）、
/// 关闭均衡器与打开均衡器页。套用预设时以脚本默认值为底再覆盖预设值。
Future<void> showEqualizerMenu(BuildContext context) async {
  await eq.initEqualizerRegistry();
  final current = eq.selectedEqualizerScript;
  eq.EqualizerDescriptor? d;
  if (current != null) {
    try {
      d = await eq.describeEqualizer(current);
    } catch (_) {
      // 读取脚本描述失败只影响预设组，切换脚本和关闭仍然可用。
    }
  }
  if (!context.mounted) return;
  final values = <String, dynamic>{...?d?.defaults, if (current != null) ...eq.equalizerOptionValues(current.id)};
  final preset = d?.presetNameOf(values);
  final presets = d?.presets ?? const <Map<String, dynamic>>[];
  final id = await showIosPullDownMenu<String>(
    context: context,
    sections: [
      IosMenuSection(title: i18n.t('equalizer_title'), [
        for (final s in eq.allEqualizerScripts) IosMenuItem('s:${s.id}', s.name, checked: s.id == current?.id),
      ]),
      if (presets.isNotEmpty)
        IosMenuSection(title: i18n.t('equalizer_preset'), [
          for (var i = 0; i < presets.length; i++)
            IosMenuItem('p:$i', localizedText(presets[i]['name']), checked: localizedText(presets[i]['name']) == preset),
        ]),
      IosMenuSection([
        IosMenuItem(_eqOff, i18n.t('equalizer_turn_off'), icon: CupertinoIcons.power),
        IosMenuItem(_eqOpen, i18n.t('equalizer_open_settings'), icon: CupertinoIcons.slider_horizontal_3),
      ]),
    ],
  );
  if (id == null) return;
  if (id == _eqOff) {
    eq.setEqualizerEnabled(false);
    toast(i18n.t('equalizer_turned_off'));
  } else if (id == _eqOpen) {
    await navigations.pushEqualizerScreen(commonState.componentIds[ComponentIds.playDetail]);
  } else if (id.startsWith('s:')) {
    final sid = id.substring(2);
    if (sid != current?.id) eq.selectEqualizer(sid);
  } else if (id.startsWith('p:') && current != null && d != null) {
    final i = int.tryParse(id.substring(2)) ?? -1;
    if (i < 0 || i >= presets.length) return;
    final v = ((presets[i]['values'] as Map?) ?? const {}).cast<String, dynamic>();
    await eq.commitEqualizerOptions(current.id, {...d.defaults, ...v});
  }
}

/// 均衡器按钮：轻点弹出 [showEqualizerMenu]，长按直接进入均衡器页。
class EqualizerBtn extends StatelessWidget {
  final PlayDetailBtnBuilder btn;
  const EqualizerBtn({super.key, required this.btn});
  @override
  Widget build(BuildContext context) => Builder(
        builder: (context) => btn(
          icon: 'equalizer',
          onPress: () => showEqualizerMenu(context),
          onLongPress: () => navigations.pushEqualizerScreen(commonState.componentIds[ComponentIds.playDetail]),
        ),
      );
}
