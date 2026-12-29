import '../modules/index.dart' as modules;
import 'handler.dart';

/// 客户端暴露给服务端的全部远程调用方法。
final Map<String, Function> callObj = {
  ...handler,
  ...modules.callObj,
};
