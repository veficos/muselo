import 'dislike/handler.dart' as dislike;
import 'list/handler.dart' as list;

final Map<String, Function> callObj = {
  ...list.handler,
  ...dislike.handler,
};

const featureVersion = {'list': 1, 'dislike': 1};
