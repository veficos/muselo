import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../core/list.dart';
import '../../lang/i18n.dart';
import '../../store/list/hook.dart';
import '../../store/list/state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../common/my_list_icon.dart';
import '../common/user_list_prompt.dart';
import '../ios/ios_list.dart';
import '../ios/ios_theme.dart';

class MusicAddList extends StatelessWidget {
  /// 单曲添加时传入，用于标记已包含该歌曲的列表；批量时为 null。
  final Map<String, dynamic>? musicInfo;

  /// 批量添加/移动时排除的来源列表。
  final dynamic excludeListId;
  final void Function(Map<String, dynamic> listInfo) onPress;
  const MusicAddList({super.key, this.musicInfo, this.excludeListId, required this.onPress});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MyListsBuilder(builder: (context, allList) {
      final system = <Map<String, dynamic>>[];
      final user = <Map<String, dynamic>>[];
      for (final l in allList) {
        if (excludeListId != null && legacyJsonEqual(l['id'], excludeListId)) continue;
        (isSystemListId(l['id']) ? system : user).add(l);
      }
      Widget row(Map<String, dynamic> l) => _Row(key: ValueKey(l['id']), listInfo: l, musicInfo: musicInfo, onPress: onPress);
      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
        children: [
          if (system.isNotEmpty) IosSection(children: [for (final l in system) row(l)]),
          if (user.isNotEmpty) IosSection(children: [for (final l in user) row(l)]),
          IosSection(children: [
            IosRow(
              title: context.t('list_create'),
              tinted: true,
              leading: Icon(CupertinoIcons.plus_circle_fill, size: scaleSizeW(24), color: IosColors.tint(theme)),
              onTap: () => promptCreateUserList(context, listState.userList.length, stampLocation: false),
            ),
          ]),
        ],
      );
    });
  }
}

class _Row extends StatefulWidget {
  final Map<String, dynamic> listInfo;
  final Map<String, dynamic>? musicInfo;
  final void Function(Map<String, dynamic> listInfo) onPress;
  const _Row({super.key, required this.listInfo, required this.musicInfo, required this.onPress});
  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _isExists = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(covariant _Row o) {
    super.didUpdateWidget(o);
    if (!legacyJsonEqual(o.listInfo['id'], widget.listInfo['id']) || o.musicInfo?['id'] != widget.musicInfo?['id']) _check();
  }

  /// 对应 useMusicExistsList
  void _check() {
    final mi = widget.musicInfo;
    if (mi == null) {
      _isExists = false;
      return;
    }
    getListMusics(widget.listInfo['id']).then((musics) {
      if (mounted) setState(() => _isExists = musics.any((s) => legacyJsonEqual(s['id'], mi['id'])));
    });
  }

  @override
  Widget build(BuildContext context) {
    return IosRow(
      title: myListName(context, widget.listInfo),
      leading: Opacity(opacity: _isExists ? 0.5 : 1, child: MyListIconTile(id: widget.listInfo['id'])),
      value: _isExists ? context.t('list_add_added') : null,
      onTap: () {
        if (_isExists) {
          IosHaptics.light();
          toast(i18n.t('list_add_tip_exists'));
          return;
        }
        IosHaptics.selection();
        widget.onPress(widget.listInfo);
      },
    );
  }
}
