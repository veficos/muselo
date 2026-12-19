import 'utils.dart';

/// 取哔哩哔哩歌曲的音频地址（与 muselo-source 里的 Bilibili 音源脚本同一逻辑；
/// 当前音乐源脚本不支持哔哩哔哩时由应用直接解析）。
/// [quality] 为 128k 时取最接近 128kbps 的音轨，否则取码率最高的音轨。
Future<({String url, String type})> biResolveMusicUrl(String songmid, String quality) async {
  if (songmid.startsWith('au')) {
    // 音频区的旧歌曲（listen1 的 bitrack_<sid>）
    final data = await biGet('https://www.bilibili.com/audio/music-service-c/web/url?sid=${songmid.substring(2)}&privilege=2&quality=2');
    final cdns = data is Map ? data['cdns'] : null;
    if (cdns is! List || cdns.isEmpty) throw Exception('bilibili: no audio');
    return (url: cdns.first.toString(), type: '320k');
  }
  final (bvid, cidText) = biParseSongmid(songmid);
  var cid = cidText;
  if (cid == null) {
    final view = await biView(bvid);
    cid = (view['cid'] ?? (view['pages'] as List?)?.firstOrNull?['cid'])?.toString();
    if (cid == null) throw Exception('bilibili: no cid');
  }
  final data = await biGet('https://api.bilibili.com/x/player/playurl?fnval=16&bvid=$bvid&cid=$cid');
  final dash = data is Map ? data['dash'] : null;
  final audios = [
    if (dash is Map && dash['audio'] is List)
      for (final a in dash['audio'] as List)
        if (a is Map && _urls(a).isNotEmpty) a,
  ]..sort((a, b) => ((b['bandwidth'] ?? 0) as num).compareTo((a['bandwidth'] ?? 0) as num));
  if (audios.isEmpty) {
    // 没有 DASH 音轨（极少数老视频）：用整段视频地址，播放器只取声音
    final durl = data is Map ? data['durl'] : null;
    if (durl is List && durl.isNotEmpty && durl.first is Map) return (url: durl.first['url'].toString(), type: '128k');
    throw Exception('bilibili: no audio');
  }
  Map pick = audios.first;
  var type = '320k';
  if (quality == '128k') {
    // 码率最接近 128kbps 的一条
    pick = audios.reduce((a, b) =>
        (((a['bandwidth'] ?? 0) as num) - 128000).abs() <= (((b['bandwidth'] ?? 0) as num) - 128000).abs() ? a : b);
    type = '128k';
  }
  return (url: _preferredUrl(pick), type: type);
}

List<String> _urls(Map a) => [
      for (final u in [a['baseUrl'] ?? a['base_url'], ...?((a['backupUrl'] ?? a['backup_url']) as List?)])
        if (u != null && u.toString().startsWith('http')) u.toString(),
    ];

/// PCDN 节点（`*.mcdn.bilivideo.cn` 带非标准端口）经常连不上，优先用普通 CDN（upos / bilivideo.com）。
String _preferredUrl(Map a) {
  final urls = _urls(a);
  bool pcdn(String u) {
    final uri = Uri.tryParse(u);
    return uri == null || uri.host.contains('mcdn.') || (uri.hasPort && uri.port != 443 && uri.port != 80);
  }
  return urls.firstWhere((u) => !pcdn(u) && Uri.parse(u).host.contains('bilivideo.com'),
      orElse: () => urls.firstWhere((u) => !pcdn(u), orElse: () => urls.first));
}
