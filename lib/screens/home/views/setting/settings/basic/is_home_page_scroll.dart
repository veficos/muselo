import '../../components/setting_switch.dart';

/// 竖屏首页左右滑动切换标签页。横向手势归分页后，列表行的「左滑移除」会关掉，所以用页脚说明这一点。
class IsHomePageScroll extends SettingFooterSwitch {
  const IsHomePageScroll({super.key})
      : super('common.homePageScroll', 'setting_basic_home_page_scroll', helpDescKey: 'setting_basic_home_page_scroll_tip');
}
