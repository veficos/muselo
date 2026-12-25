import '../../components/setting_switch.dart';

/// 竖屏首页左右滑动切换标签页。开启后横向手势归分页，列表行的「左滑移除」随之关闭，页脚会说明这一点。
class IsHomePageScroll extends SettingFooterSwitch {
  const IsHomePageScroll({super.key})
      : super('common.homePageScroll', 'setting_basic_home_page_scroll', helpDescKey: 'setting_basic_home_page_scroll_tip');
}
