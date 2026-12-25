import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show toggleDesktopLyricLock;
import '../../components/setting_switch.dart';

class IsLockLyric extends SettingSwitch {
  const IsLockLyric({super.key}) : super('desktopLyric.isLock', 'setting_lyric_desktop_lock', onChange: _update);

  // 先通知原生歌词窗，成功后再写入设置。
  static void _update(bool value) {
    toggleDesktopLyricLock(value).then((_) {
      updateSetting({'desktopLyric.isLock': value});
    });
  }
}
