import 'dislike/handler.dart' as dislike;
import 'list/handler.dart' as list;

/// 所有同步模块的远程调用方法合集。
final Map<String, Function> callObj = {
  ...list.handler,
  ...dislike.handler,
};

/// 各同步模块的协议版本；与服务端声明的版本一致才启用该模块。
const featureVersion = {'list': 1, 'dislike': 1};
