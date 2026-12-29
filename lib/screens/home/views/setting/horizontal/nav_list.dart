import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart' show IosIconTile;
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/global_data.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../components/glass/chrome_inset.dart';
import '../catalog.dart';
import '../main.dart';
import '../../../../../theme/tokens/tokens.dart';

// 导航中的一项：图标色块 + 标题，选中项高亮。
class _ListItem extends StatelessWidget {
  final SettingScreenIds id;
  final String activeId;
  final void Function(SettingScreenIds id) onPress;
  final double height;
  const _ListItem({super.key, required this.id, required this.activeId, required this.onPress, required this.height});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = activeId == id;
    final entry = settingEntryOf(id);
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm, vertical: MuseloSpace.hair),
        child: Semantics(
          button: true,
          selected: active,
          child: MuseloTouchableOpacity(
            onPress: () => onPress(id),
            child: AnimatedContainer(
              duration: MuseloMotion.of(context, MuseloMotion.control),
              curve: MuseloMotion.standardCurve,
              padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm),
              decoration: ShapeDecoration(
                color: active ? theme.tokens.accentWash : MuseloColors.transparent,
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.md)),
              ),
              child: Row(children: [
                if (entry != null) ...[
                  IosIconTile(entry.icon, size: 24, color: entry.color),
                  SizedBox(width: MuseloSpace.sm),
                ],
                Expanded(
                  child: MuseloText(
                    entry?.title(context) ?? context.t('setting_$id'),
                    numberOfLines: 1,
                    size: MuseloType.ptCallout,
                    fontWeight: active ? MuseloType.semibold : MuseloType.regular,
                    color: active ? theme.tokens.accent : theme.tokens.label,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// 横屏设置页左侧的二级页导航列表。
class NavList extends StatefulWidget {
  final void Function(SettingScreenIds id) onChangeId;
  const NavList({super.key, required this.onChangeId});
  @override
  State<NavList> createState() => _NavListState();
}

  // 当前二级页记在全局 muselo.settingActiveId，重新进入设置时保留。
class _NavListState extends State<NavList> {
  String _activeId = muselo.settingActiveId;

  void _handleChangeId(SettingScreenIds id) {
    widget.onChangeId(id);
    setState(() => _activeId = id);
    muselo.settingActiveId = id;
  }

  @override
  Widget build(BuildContext context) {
    // 可点区域至少 44pt（与 IosRow 一致），上下各留发丝间距
    final itemHeight = IosMetrics.touchTarget + MuseloSpace.hair * 2;
    return ListView.builder(
      padding: EdgeInsets.only(top: MuseloSpace.sm, bottom: ChromeInset.bottomOf(context)),
      itemCount: availableSettingScreens.length,
      itemExtent: itemHeight,
      itemBuilder: (context, index) {
        final item = availableSettingScreens[index];
        return _ListItem(key: ValueKey(item), id: item, activeId: _activeId, onPress: _handleChangeId, height: itemHeight);
      },
    );
  }
}
