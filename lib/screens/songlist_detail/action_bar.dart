import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../../desktop/shell/controls.dart' show DesktopButton;
import '../../utils/platform_features.dart' show isDesktopPlatform;

import '../../components/glass/glass.dart';
import '../../lang/i18n.dart';
import '../../store/list/hook.dart';
import '../../store/songlist/state.dart';
import '../../utils/pixel_ratio.dart';
import 'list_action.dart';
import 'state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';

/// 歌单详情页的「播放全部」与「收藏歌单」按钮。手机端是两个平分宽度的玻璃胶囊，PC 端是两个桌面按钮。
/// 详情尚未加载（没有歌单名）时两个按钮都不响应；收藏状态随「我的列表」变化。
class ActionBar extends StatelessWidget {
  const ActionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final info = useListInfo(context);
    Widget btn(String label, IconData icon, VoidCallback onPress, {bool primary = false, Color? color}) => Expanded(
          child: GlassPillButton(
            label,
            icon: icon,
            onPress: onPress,
            primary: primary,
            color: color,
            // 必须 expand：否则点按区外框会把胶囊收缩到文字宽度，无法各占一半。
            expand: true,
            height: 44,
            padding: EdgeInsets.symmetric(horizontal: scaleSizeW(8)),
          ),
        );
    if (isDesktopPlatform) {
      void play() {
        if ((songlistState.listDetailInfo.info['name']?.toString() ?? '').isEmpty) return;
        handlePlay(info['id'].toString(), info['source'].toString(), songlistState.listDetailInfo.list);
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        DesktopButton(label: context.t('play_all'), icon: CupertinoIcons.play_fill, primary: true, onTap: play),
        const SizedBox(width: 10),
        MyListsBuilder(builder: (context, allList) {
          final collected = findCollectedList(info['id'].toString(), info['source'].toString(), allList) != null;
          return DesktopButton(
            label: context.t(collected ? 'collect_songlist_collected' : 'collect_songlist'),
            icon: collected ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
            color: collected ? context.theme.tokens.favorite : null,
            onTap: () {
              final name = songlistState.listDetailInfo.info['name']?.toString() ?? '';
              if (name.isNotEmpty) handleCollect(info['id'].toString(), info['source'].toString(), name);
            },
          );
        }),
      ]);
    }
    return GlassLayer(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.gutter, MuseloSpace.sm, MuseloSpace.gutter, MuseloSpace.lg),
        child: Row(
          children: [
            btn(context.t('play_all'), CupertinoIcons.play_fill, () {
              if ((songlistState.listDetailInfo.info['name']?.toString() ?? '')
                  .isEmpty)
                return;
              handlePlay(
                info['id'].toString(),
                info['source'].toString(),
                songlistState.listDetailInfo.list,
              );
            }, primary: true),
            SizedBox(width: MuseloSpace.md),
            MyListsBuilder(
              builder: (context, allList) {
                final collected = findCollectedList(info['id'].toString(), info['source'].toString(), allList) != null;
                return btn(
                  context.t(collected ? 'collect_songlist_collected' : 'collect_songlist'),
                  collected ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                  () {
                    final name = songlistState.listDetailInfo.info['name']?.toString() ?? '';
                    if (name.isEmpty) return;
                    handleCollect(info['id'].toString(), info['source'].toString(), name);
                  },
                  color: collected ? context.theme.tokens.favorite : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
