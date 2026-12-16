import '../../config/global_data.dart';

class CommonState {
  double fontSize = muselo.fontSize;
  double statusbarHeight = 0;

  /// `ComponentIds` 中的名称 -> componentId（路由名/唯一 id）
  Map<String, String> componentIds = {};
  String navActiveId = 'nav_search';
  String lastNavActiveId = 'nav_search';
  String? bgPic;
}

final commonState = CommonState();
