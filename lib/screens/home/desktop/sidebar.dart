import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/text.dart';
import '../../../components/glass/glass.dart';
import '../../../config/constant.dart';
import '../../../lang/i18n.dart';
import '../../../store/common/hook.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../components/common/icon.dart' show styledIcon;
import '../../../core/common.dart' show setNavActiveId;

/// 桌面版侧边栏宽度（逻辑像素）。
const double kDesktopSidebarWidth = 220;

const _navIcons = <String, (IconData, IconData)>{
  'nav_search': (CupertinoIcons.search, CupertinoIcons.search),
  'nav_songlist': (CupertinoIcons.house, CupertinoIcons.house_fill),
  'nav_top': (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill),
  'nav_love': (CupertinoIcons.heart, CupertinoIcons.heart_fill),
  'nav_setting': (CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
};

/// 桌面版左侧导航：应用名、搜索 + [navMenus] 四个页面入口（与手机标签栏同一组页面、同一套图标），
/// 悬停高亮、当前页用强调色底；快捷键 Ctrl+1…4 见 desktop/index.dart。
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return GlassSurface(
      grouped: true,
      radius: MuseloRadius.scaled(18),
      child: SizedBox(
        width: kDesktopSidebarWidth,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 18),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.asset('assets/images/muselo-logo.png', width: 28, height: 28, fit: BoxFit.cover),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MuseloText('Muselo', size: 17, fontWeight: MuseloType.bold, color: theme.tokens.label, numberOfLines: 1),
                ),
              ]),
            ),
            NavActiveIdBuilder(
              builder: (context, activeId) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _SidebarItem(id: 'nav_search', active: activeId == 'nav_search', shortcut: 'Ctrl+F'),
                const SizedBox(height: 8),
                for (final (i, m) in navMenus.indexed)
                  _SidebarItem(id: m.id, active: m.id == activeId, shortcut: 'Ctrl+${i + 1}'),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  final String id;
  final bool active;
  final String shortcut;
  const _SidebarItem({required this.id, required this.active, required this.shortcut});
  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = widget.active;
    final color = active ? MuseloGlass.accent(theme) : theme.tokens.label;
    final icons = _navIcons[widget.id] ?? (CupertinoIcons.circle, CupertinoIcons.circle_fill);
    final label = context.t(widget.id);
    final background = active
        ? MuseloGlass.accentWash(theme)
        : _hover
            ? theme.tokens.highlight
            : const Color(0x00000000);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      hint: widget.shortcut,
      child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: active ? null : () => setNavActiveId(widget.id),
            child: AnimatedContainer(
              duration: MuseloMotion.of(context, MuseloMotion.fast),
              height: 38,
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(MuseloRadius.scaled(10))),
              child: Row(children: [
                Icon(styledIcon(icons, active), size: 18, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: MuseloText(label, size: 14, color: color, numberOfLines: 1, fontWeight: active ? MuseloType.semibold : MuseloType.medium),
                ),
              ]),
            ),
          ),
        ),
    );
  }
}
