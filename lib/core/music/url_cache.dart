import '../../models/types.dart';
import '../../plugins/player/utils.dart' show isCached;
import '../../utils/data.dart' as data;

// 缓存播放地址的有效期判断：尽量从地址本身读出过期时间，读不出时按保存时间估算。
// 目的是不再拿过期地址去播放、等出错后才刷新。

/// 看不出过期时间的播放地址最多复用多久。各平台 CDN 链接的有效期从二十分钟到一天不等，
/// 音乐源返回的中转地址也多有时效，超过这个时间就重新获取。
const musicUrlFallbackTtl = Duration(minutes: 50);

/// 提前这么久视为过期，留出缓冲与断点续传的时间，避免播到一半地址失效。
const _expiryMargin = Duration(minutes: 3);

/// 是否在合理的 Unix 秒时间戳范围内（2020 年至 2100 年），用来排除同名但不是时间的参数。
bool _plausibleUnix(int s) => s > 1577836800 && s < 4102444800;

/// 把秒或毫秒时间戳字符串解析为 UTC 时间，不合理时返回 null。
DateTime? _unixSeconds(String? v) {
  final n = int.tryParse(v ?? '');
  if (n == null) return null;
  // 超过 1e11 的按毫秒时间戳处理
  final s = n > 100000000000 ? n ~/ 1000 : n;
  return _plausibleUnix(s) ? DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true) : null;
}

/// 从播放地址本身读出的过期时间；看不出时为 null。
///
/// - 查询参数（键不区分大小写）里的 Unix 时间：`deadline`（哔哩哔哩）、`expire`、`expires`、`x-expires`、
///   `x-oss-expires`、`e`（部分 CDN）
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
      // 路径里是北京时间（UTC+8），换算成 UTC
      return DateTime.utc(g[0], g[1], g[2], g[3], g[4], g[5]).subtract(const Duration(hours: 8));
    }
  }
  return null;
}

/// 缓存的播放地址现在能否直接使用。
///
/// 能读出过期时间时按它（减去安全余量）判断；否则按保存时间 [savedAt]（毫秒）加 [musicUrlFallbackTtl]。
/// 旧版本保存的地址没有保存时间，按已过期处理。[now] 仅供测试。
bool musicUrlFresh(String url, int? savedAt, {DateTime? now}) {
  final t = (now ?? DateTime.now()).toUtc();
  final expiry = musicUrlExpiry(url);
  if (expiry != null) return t.isBefore(expiry.subtract(_expiryMargin));
  if (savedAt == null) return false;
  final saved = DateTime.fromMillisecondsSinceEpoch(savedAt, isUtc: true);
  return t.isBefore(saved.add(musicUrlFallbackTtl));
}

/// 取缓存的播放地址；地址已过期时返回空串，调用方随即重新获取。非 http 地址（本地文件）直接返回。
///
/// 播放缓存按地址命名文件：歌曲已完整缓存时，即使地址过期也照样返回，播放器直接读本地文件，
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
