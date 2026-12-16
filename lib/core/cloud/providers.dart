import 'drive.dart';
import 'providers/alist.dart';
import 'providers/aliyun_web.dart';
import 'providers/baidu.dart';
import 'providers/box.dart';
import 'providers/cloud115.dart';
import 'providers/cloud123.dart';
import 'providers/cloud139.dart';
import 'providers/cloud189.dart';
import 'providers/dropbox.dart';
import 'providers/emby.dart';
import 'providers/google_drive.dart';
import 'providers/guangya.dart';
import 'providers/network_share.dart';
import 'providers/onedrive.dart';
import 'providers/pikpak.dart';
import 'providers/plex.dart';
import 'providers/quark.dart';
import 'providers/webdav.dart';

/// 支持的网盘，按显示顺序排列。前 5 个用网页登录；其余走开放平台授权，
/// 需要在编译时用 --dart-define 提供开发者应用参数，缺参数时列出但不可登录。
final cloudProviders = <CloudProviderInfo>[
  aliyunWebProvider,
  quarkProvider,
  guangyaProvider,
  cloud139Provider,
  cloud189Provider,
  cloud115Provider,
  cloud123Provider,
  baiduProvider,
  pikpakProvider,
  googleDriveProvider,
  onedriveProvider,
  dropboxProvider,
  boxProvider,
];

/// 网络存储（设置 › 网络存储），按显示顺序排列。
final networkProviders = <CloudProviderInfo>[smbProvider, webdavProvider, ftpProvider, nfsProvider, alistProvider];

/// 媒体服务器（设置 › 媒体服务器），按显示顺序排列。
final mediaServerProviders = <CloudProviderInfo>[plexProvider, embyProvider, jellyfinProvider];

CloudProviderInfo? cloudProviderById(String id) {
  for (final p in [...cloudProviders, ...networkProviders, ...mediaServerProviders]) {
    if (p.id == id) return p;
  }
  return null;
}
