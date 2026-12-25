import '../../../../../../utils/platform_features.dart';
import '../../components/setting_switch.dart';

/// 通知栏（Android）/ 锁定屏幕（iOS 的「正在播放」）上是否显示专辑封面。
class IsShowNotificationImage extends SettingSwitch {
  IsShowNotificationImage({super.key})
      : super('player.isShowNotificationImage', isIosPlatform ? 'setting_play_show_lock_screen_image' : 'setting_play_show_notification_image');
}
