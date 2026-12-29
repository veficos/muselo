import '../modules/index.dart';
import '../../../../utils/legacy_undefined.dart';
import '../../../../utils/legacy_string.dart';
import '../../message2call.dart' show Msg2CallError;
import '../socket.dart';

/// 连接建立后的握手方法。
final Map<String, Function> handler = {
  // 返回客户端要启用的模块：只启用与服务端版本一致的模块。
  // serverType 为 'desktop-app' | 'server'；supportedFeatures 为 {list?: number, dislike?: number}。
  'getEnabledFeatures':
      (
        SyncSocket socket, [
        dynamic serverType = legacyUndefined,
        dynamic supportedFeatures = legacyUndefined,
      ]) async {
        final features = <String, dynamic>{};
        if (legacyNullish(supportedFeatures)) {
          throw Msg2CallError(
            "Cannot read property 'list' of ${legacyString(supportedFeatures)}",
          );
        }
        if (legacyJsonEqual(
          featureVersion['list'],
          legacyProperty(supportedFeatures, 'list'),
        )) {
          features['list'] = {'skipSnapshot': false};
        }
        if (legacyJsonEqual(
          featureVersion['dislike'],
          legacyProperty(supportedFeatures, 'dislike'),
        )) {
          features['dislike'] = {'skipSnapshot': false};
        }
        return features;
      },
};
