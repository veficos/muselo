import '../modules/index.dart' as modules;
import 'handler.dart';

final Map<String, Function> callObj = {
  ...handler,
  ...modules.callObj,
};
