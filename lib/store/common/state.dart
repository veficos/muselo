import '../../config/global_data.dart';

/// 全局通用界面状态（单例 [commonState]）；只应通过 action.dart 中的函数修改，以便广播事件。
class CommonState {
  double fontSize = muselo.fontSize;
  double statusbarHeight = 0;

  /// 已打开页面的登记表：ComponentIds 中的名称 → 组件 id（路由的唯一 id）。
  Map<String, String> componentIds = {};
  String navActiveId = 'nav_search';
  String lastNavActiveId = 'nav_search';
  String? bgPic;
}

final commonState = CommonState();
