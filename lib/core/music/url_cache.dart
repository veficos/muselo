import '../../models/types.dart';
import '../../plugins/player/utils.dart' show isCached;
import '../../utils/data.dart' as data;

/// 看不出过期时间的播放地址最多复用多久。各平台 CDN 链接的有效期从二十分钟到一天不等，
/// 音乐源返回的中转地址也多有时效；超过这个时间就重新取，不再等播放出错后才刷新。
const musicUrlFallbackTtl = Duration(minutes: 50);

/// 提前这么久视为过期：留出缓冲与断点续传的时间，避免播到一半地址失效。
const _expiryMargin = Duration(minutes: 3);

/// 合理的 Unix 秒时间戳范围（2020 年至 2100 年），用来排除同名但不是时间的参数。
bool _plausibleUnix(int s) => s > 1577836800 && s < 4102444800;

DateTime? _unixSeconds(String? v) {
  final n = int.tryParse(v ?? '');
  if (n == null) return null;
  // 毫秒时间戳
  final s = n > 100000000000 ? n ~/ 1000 : n;
  return _plausibleUnix(s) ? DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true) : null;
}

/// 从播放地址本身读出的过期时间；看不出时为 null。
///
/// - 查询参数里的 Unix 时间：`deadline`（哔哩哔哩）、`expire` / `expires` / `Expires`、`x-expires`、`e`（部分 CDN）
/// - S3 签名：`X-Amz-Date` + `X-Amz-Expires`
/// - 网易云：路径第一段是北京时间的 `yyyyMMddHHmmss` 过期时间
DateTime? musicUrlExpiry(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;
  final q = <String, String>{
    for (final e in uri.queryParameters.entries) e.key.toLowerCase(): e.value,
  };
  for (final key in const ['deadline', 'expire', 'expires', 'x-expires', 'x-oss-expires', 'e']) {
    final t = _unixSeconds(q[key]);
    if (t != null) return t;
  }
  final amzDate = q['x-amz-date'], amzExpires = int.tryParse(q['x-amz-expires'] ?? '');
  if (amzDate != null && amzExpires != null) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$').firstMatch(amzDate);
    if (m != null) {
      final g = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      return DateTime.utc(g[0], g[1], g[2], g[3], g[4], g[5]).add(Duration(seconds: amzExpires));
    }
  }
  if (uri.host.endsWith('music.126.net') && uri.pathSegments.isNotEmpty) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})$').firstMatch(uri.pathSegments.first);
    if (m != null) {
      final g = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      // 北京时间（UTC+8）
      return DateTime.utc(g[0], g[1], g[2], g[3], g[4], g[5]).subtract(const Duration(hours: 8));
    }
  }
  return null;
}

/// 缓存的播放地址现在还能不能直接用。[savedAt] 为保存时间（毫秒）；旧版本存的地址没有保存时间，按已过期处理。
bool musicUrlFresh(String url, int? savedAt, {DateTime? now}) {
  final t = (now ?? DateTime.now()).toUtc();
  final expiry = musicUrlExpiry(url);
  if (expiry != null) return t.isBefore(expiry.subtract(_expiryMargin));
  if (savedAt == null) return false;
  final saved = DateTime.fromMillisecondsSinceEpoch(savedAt, isUtc: true);
  return t.isBefore(saved.add(musicUrlFallbackTtl));
}

/// 取缓存的播放地址；地址已过期时返回空字符串（调用方随即重新获取）。
///
/// 播放缓存按地址命名文件：歌曲已经完整缓存时，即使地址过期也照样返回，播放器直接读本地文件，
/// 不必联网，也不会因为换了地址而重新下载一遍。
Future<String> getUsableCachedMusicUrl(MusicInfo musicInfo, String quality) async {
  final entry = await data.getMusicUrlEntry(musicInfo, quality);
  if (entry == null) return '';
  final url = entry.url;
  if (!url.startsWith('http')) return url;
  if (musicUrlFresh(url, entry.savedAt)) return url;
  if (await isCached(url)) return url;
  return '';
}
