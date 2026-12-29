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

/// 网盘列表（按界面显示顺序）。
///
/// 前 5 个走网页/扫码登录；其余走开放平台 OAuth，开发者应用参数只能在编译时用 `--dart-define`
/// 注入，缺参数时仍会列出但无法登录。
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

/// 网络存储类来源（设置 › 网络存储），按显示顺序排列。
final networkProviders = <CloudProviderInfo>[smbProvider, webdavProvider, ftpProvider, nfsProvider, alistProvider];

/// 媒体服务器类来源（设置 › 媒体服务器），按显示顺序排列。
final mediaServerProviders = <CloudProviderInfo>[plexProvider, embyProvider, jellyfinProvider];

/// 在全部三类来源中按 [CloudProviderInfo.id] 查找，找不到返回 null。
CloudProviderInfo? cloudProviderById(String id) {
  for (final p in [...cloudProviders, ...networkProviders, ...mediaServerProviders]) {
    if (p.id == id) return p;
  }
  return null;
}
