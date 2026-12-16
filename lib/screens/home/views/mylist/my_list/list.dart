import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../components/common/my_list_icon.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/list.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/list/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/frame.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../utils/pixel_ratio.dart';

class MyListList extends StatelessWidget {
  final void Function(Map<String, dynamic> listInfo, int index, Rect? anchor) onShowMenu;
  final void Function(int index) onCreate;
  const MyListList({super.key, required this.onShowMenu, required this.onCreate});

  // IosRow 自带轻触反馈，这里不再重复
  void _handleToggleList(Map<String, dynamic> item) {
    appEvent.changeLoveListVisible(false);
    requestAnimationFrame(() => setActiveList(item['id']));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MyListsBuilder(
      builder: (context, allList) => ActiveListIdBuilder(
        builder: (context, activeId) {
          final system = <(int, Map<String, dynamic>)>[];
          final user = <(int, Map<String, dynamic>)>[];
          for (var i = 0; i < allList.length; i++) {
            final id = allList[i]['id'];
            (isSystemListId(id) ? system : user).add((i, allList[i]));
          }
          Widget row((int, Map<String, dynamic>) entry) => _ListRow(
                key: ValueKey(entry.$2['id']),
                item: entry.$2,
                index: entry.$1,
                active: legacyJsonEqual(activeId, entry.$2['id']),
                onPress: _handleToggleList,
                onShowMenu: onShowMenu,
              );
          return ListView(
            shrinkWrap: true,
            padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
            children: [
              if (system.isNotEmpty) IosSection(children: [for (final e in system) row(e)]),
              if (user.isNotEmpty) IosSection(children: [for (final e in user) row(e)]),
              IosSection(children: [
                IosRow(
                  title: context.t('list_create'),
                  tinted: true,
                  leading: Icon(CupertinoIcons.plus_circle_fill, size: scaleSizeW(24), color: IosColors.tint(theme)),
                  onTap: () => onCreate(allList.length - 1),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool active;
  final void Function(Map<String, dynamic> item) onPress;
  final void Function(Map<String, dynamic> item, int index, Rect? anchor) onShowMenu;
  const _ListRow({super.key, required this.item, required this.index, required this.active, required this.onPress, required this.onShowMenu});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = myListName(context, item);
    return Semantics(
      selected: active,
      child: IosRow(
        title: name,
        leading: MyListIconTile(id: item['id']),
        onTap: active ? () => appEvent.changeLoveListVisible(false) : () => onPress(item),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          ListFetchingBuilder(
            listId: item['id'],
            builder: (context, fetching) => fetching
                ? Padding(
                    padding: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
                    child: CupertinoActivityIndicator(radius: scaleSizeW(8), color: IosColors.secondaryLabel(theme)),
                  )
                : const SizedBox.shrink(),
          ),
          if (active) Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(20), color: IosColors.tint(theme)),
          Semantics(
            button: true,
            label: '${context.t('list_more')} $name',
            excludeSemantics: true,
            child: Builder(builder: (context) => MuseloTouchableOpacity(
              activeOpacity: 0.5,
              onPress: () => onShowMenu(item, index, iosMenuAnchorOf(context)),
              child: SizedBox.square(
                dimension: MuseloSize.touchTarget,
                child: Center(child: Icon(CupertinoIcons.ellipsis_circle, size: scaleSizeW(22), color: IosColors.tint(theme))),
              ),
            )),
          ),
        ]),
      ),
    );
  }
}
