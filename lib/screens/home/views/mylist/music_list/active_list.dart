import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../index.dart' show myListOpenedId;

import '../../../../../components/common/my_list_icon.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../components/ios/ios_tab_header.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/list.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/list/hook.dart';
import '../../../../../store/list/state.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/data.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../utils/pixel_ratio.dart';

class ActiveList extends StatefulWidget {
  final VoidCallback onShowSearchBar;
  final VoidCallback onScrollToTop;
  final VoidCallback? onBack;

  /// 右上角「⋯」：参数是按钮组的屏幕矩形，菜单从它下方展开。
  final void Function(Rect? anchor) onShowMenu;
  const ActiveList({super.key, required this.onShowSearchBar, required this.onScrollToTop, required this.onShowMenu, this.onBack});
  @override
  State<ActiveList> createState() => ActiveListState();
}

class ActiveListState extends State<ActiveList> {
  final _buttonsKey = GlobalKey();
  bool _visibleBar = true;
  void setVisibleBar(bool visible) => setState(() => _visibleBar = visible);

  /// 顶栏尾部（「⋯」所在处）的矩形：菜单与它的尾边对齐、在顶栏下方展开。
  Rect? _menuAnchor() {
    final ctx = _buttonsKey.currentContext;
    final r = ctx == null ? null : iosMenuAnchorOf(ctx);
    if (r == null) return null;
    return Rect.fromLTRB(r.right - IosMetrics.touchTarget - MuseloSpace.sm, r.top, r.right - MuseloSpace.sm, r.bottom);
  }

  @override
  void initState() {
    super.initState();
    // 恢复上次打开的列表；若此时桌面侧边栏已经要求打开某个列表，以那个为准（异步读取晚到会把它覆盖掉）。
    getListPrevSelectId().then((id) {
      if (myListOpenedId.value == null) setActiveList(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IgnorePointer(
      ignoring: !_visibleBar,
      child: AnimatedOpacity(
        opacity: _visibleBar ? 1 : 0,
        duration: MuseloMotion.of(context, MuseloMotion.fast),
        child: SettingValueBuilder<dynamic>(
          settingKey: 'common.langId',
          builder: (context, _) => ActiveListIdBuilder(
            builder: (context, id) => MyListsBuilder(
              builder: (context, allList) {
                final info = allList.where((l) => legacyJsonEqual(l['id'], id)).firstOrNull ?? <String, dynamic>{'id': id, 'name': ''};
                final name = myListName(context, info);
                return KeyedSubtree(key: _buttonsKey, child: IosTabHeader(
                  title: name,
                  semanticLabel: '${context.t('mylist_title')}: $name',
                  onTitlePress: () => appEvent.changeLoveListVisible(true),
                  onTitleLongPress: widget.onScrollToTop,
                  onBack: widget.onBack,
                  backLabel: context.t('nav_love'),
                  tile: MyListIconTile(id: id, size: 32),
                  indicator: ListFetchingBuilder(
                    listId: id,
                    builder: (context, fetching) => fetching
                        ? CupertinoActivityIndicator(radius: scaleSizeW(7), color: IosColors.secondaryLabel(theme))
                        // 与首页平台标题、IosTabHeader 默认箭头一致：13pt、标签色
                        : Icon(CupertinoIcons.chevron_down, size: scaleSizeW(13), color: theme.tokens.label),
                  ),
                  actions: [
                    IosHeaderAction(CupertinoIcons.search, context.t('list_search_placeholder'), widget.onShowSearchBar),
                    IosHeaderAction(CupertinoIcons.ellipsis, context.t('list_more'), () {
                      if (listState.activeListId != null) widget.onShowMenu(_menuAnchor());
                    }),
                  ],
                ));
              },
            ),
          ),
        ),
      ),
    );
  }
}
