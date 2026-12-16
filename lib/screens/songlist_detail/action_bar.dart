import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/glass/glass.dart';
import '../../lang/i18n.dart';
import '../../store/list/hook.dart';
import '../../store/songlist/state.dart';
import '../../utils/pixel_ratio.dart';
import 'list_action.dart';
import 'state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';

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
            height: 44,
            padding: EdgeInsets.symmetric(horizontal: scaleSizeW(8)),
          ),
        );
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
