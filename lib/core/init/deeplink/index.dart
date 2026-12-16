import '../../../utils/native_modules/linking.dart';

import '../../../utils/fs.dart';
import 'file_action.dart';
import 'music_action.dart';
import 'player_action.dart';
import 'songlist_action.dart';
import 'utils.dart';

({String type, String action, Map<String, dynamic> params}) parseLinkAction(String link) {
  final parts = link.split('?');
  final url = parts[0];
  final search = parts.length > 1 ? parts[1] : '';
  final segs = url.replaceFirst('muselo://', '').split('/');
  final type = segs.isNotEmpty ? segs[0] : '';
  final action = segs.length > 1 ? segs[1] : '';
  final paths = segs.length > 2 ? segs.sublist(2) : <String>[];
  final params = <String, dynamic>{'paths': <String>[]};
  if (search.isNotEmpty) {
    for (final param in search.split('&')) {
      final pair = param.split('=');
      params[pair[0]] = pair.length > 1 ? pair[1] : null;
    }
    final data = params['data'] as String?;
    if (data != null && data.isNotEmpty) {
      params['data'] = parseLinkJson(decodeLinkComponent(data));
    }
  }
  params['paths'] = paths.map(decodeLinkComponent).toList();
  return (type: type, action: action, params: params);
}

Future<void> _handleLinkAction(String link) async {
  final (:type, :action, :params) = parseLinkAction(link);
  switch (type) {
    case 'music':
      await handleMusicAction(action, params);
    case 'songlist':
      await handleSonglistAction(action, params);
    case 'player':
      await handlePlayerAction(action);
  }
}

Future<void> _handleFileAction(String link) async {
  final file = await stat(link);
  switch (extname(file.name)) {
    case 'json':
    case 'muselomc':
      await handleFileMuseloMcAction(file);
    case 'js':
      await handleFileJSAction(file);
    case 'ogg':
    case 'flac':
    case 'wav':
    case 'mp3':
      await handleFileMusicAction(file);
    default:
      if (!(file.mimeType?.startsWith('audio/') ?? false)) throw Exception('Unknown file type');
      await handleFileMusicAction(file);
  }
}

Future<void> runLinkAction(String link) async {
  if (link.startsWith('muselo://')) {
    try {
      await _handleLinkAction(link);
    } catch (err) {
      errorDialog(linkErrorMessage(err));
    }
  } else if (link.startsWith('file://') || link.startsWith('content://')) {
    try {
      await _handleFileAction(link);
    } catch (err) {
      errorDialog(linkErrorMessage(err));
    }
  }
}

Future<void> initDeeplink() async {
  nativeLinkingEvents.addUrlListener((url) {
    runLinkAction(url);
    // ignore: avoid_print
    print('deeplink $url');
  });
  final initialUrl = await NativeLinking.getInitialURL();
  if (initialUrl == null) return;
  // ignore: avoid_print
  print('deeplink $initialUrl');
  runLinkAction(initialUrl);
}
