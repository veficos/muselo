import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../components/ios/ios_list.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';

// 网盘、网络存储与媒体服务器的品牌图标。位图在 assets/images/cloud/<网盘 id>.png；矢量图标在 vector/ 下，
// 构建时预编译，用 [VectorGraphic] 显示。
// 图标文件取自 boxplayer 的 source-icons，品牌标识归各服务商所有，仅用于标示对应服务。
const _svg = {
  'aliyunweb', 'quark', 'guangya', 'cloud139', 'cloud189', 'cloud115', 'cloud123', 'baidu', 'pikpak', //
  'google', 'onedrive', 'dropbox', 'box', 'alist', 'ftp', 'plex', 'emby', 'jellyfin',
};
const _png = {'smb', 'nfs', 'webdav'};

// 这些图标自带圆角底色，铺满整块；其余图标加内边距放在底板上。
const _fullBleed = {'quark', 'guangya', 'cloud139', 'cloud189', 'plex', 'ftp'};

/// [providerId] 是否有内置品牌图标。
bool hasCloudProviderIcon(String providerId) => _svg.contains(providerId) || _png.contains(providerId);

/// 与 [IosIconTile] 同尺寸、同形状的品牌图标；没有图标时退回 [fallback] 符号图块。[muted] 时半透明显示。
class CloudProviderIcon extends StatelessWidget {
  final String providerId;
  final IconData fallback;
  final bool muted;
  final double size;
  const CloudProviderIcon(this.providerId, {super.key, required this.fallback, this.muted = false, this.size = 29});

  @override
  Widget build(BuildContext context) {
    if (!hasCloudProviderIcon(providerId)) return IosIconTile(fallback, muted: muted, size: size);
    final d = scaleSizeW(size);
    final radius = BorderRadius.circular(MuseloRadius.scaled(d * 0.24));
    final full = _fullBleed.contains(providerId);
    final pad = full ? 0.0 : d * 0.14;
    final path = _png.contains(providerId) ? 'assets/images/cloud/$providerId.png' : 'assets/images/cloud/vector/$providerId.svg';
    final inner = d - pad * 2;
    final image = SizedBox(
      width: inner,
      height: inner,
      child: FittedBox(
        fit: BoxFit.contain,
        child: _png.contains(providerId)
            ? Image.asset(path, width: inner, height: inner, filterQuality: FilterQuality.medium)
            : VectorGraphic(loader: AssetBytesLoader(path), width: inner),
      ),
    );
    final tile = DecoratedBox(
      decoration: ShapeDecoration(
        color: context.theme.tokens.providerTile,
        // 所有图标砖共用同一条发丝描边，让满底和带底板的图标看起来是同一组。
        shape: RoundedSuperellipseBorder(
          borderRadius: radius,
          side: BorderSide(color: context.theme.tokens.providerTileBorder, width: 0.5),
        ),
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: SizedBox(width: d, height: d, child: Center(child: image)),
      ),
    );
    return muted ? Opacity(opacity: 0.55, child: tile) : tile;
  }
}
