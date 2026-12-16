import 'package:flutter/widgets.dart';

import 'play_queue_sheet.dart';

import '../../../components/desktop_lyric_enable.dart';
import '../../../components/music_add_modal/index.dart';
import '../../../components/timeout_exit_edit_modal.dart';
import '../../../config/constant.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../core/common.dart';
import '../../../core/desktop_lyric.dart';
import '../../../lang/i18n.dart';
import '../../../navigation/navigation.dart' as navigations;
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/hook.dart';
import '../../../store/setting/state.dart';
import '../../../utils/tools.dart';

typedef PlayDetailBtnBuilder = Widget Function({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress});

String _playModeIcon(String? togglePlayMethod) => switch (togglePlayMethod) {
      MusicToggleMode.listLoop => 'list-loop',
      MusicToggleMode.random => 'list-random',
      MusicToggleMode.shuffle => 'list-shuffle',
      MusicToggleMode.list => 'list-order',
      MusicToggleMode.singleLoop => 'single-loop',
      _ => 'single',
    };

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

class PlayModeBtn extends StatelessWidget {
  final PlayDetailBtnBuilder btn;
  const PlayModeBtn({super.key, required this.btn});
  @override
  Widget build(BuildContext context) => SettingValueBuilder<String?>(
        settingKey: 'player.togglePlayMethod',
        builder: (context, togglePlayMethod) => btn(icon: _playModeIcon(togglePlayMethod), onPress: () => _toggleNextPlayMode(togglePlayMethod)),
      );
}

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

/// 播放队列：查看正在播放的列表与「稍后播放」，轻点歌曲切换播放。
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

class DesktopLyricBtn extends StatefulWidget {
  final PlayDetailBtnBuilder btn;
  const DesktopLyricBtn({super.key, required this.btn});
  @override
  State<DesktopLyricBtn> createState() => _DesktopLyricBtnState();
}

class _DesktopLyricBtnState extends State<DesktopLyricBtn> {
  final _desktopLyricEnableKey = GlobalKey<DesktopLyricEnableState>();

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

class CommentBtn extends StatelessWidget {
  final PlayDetailBtnBuilder btn;
  const CommentBtn({super.key, required this.btn});
  @override
  Widget build(BuildContext context) => btn(
        icon: 'comment',
        onPress: () => navigations.pushCommentScreen(commonState.componentIds[ComponentIds.playDetail]),
      );
}
