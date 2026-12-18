import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/modal.dart';
import '../../components/common/text.dart';
import '../../components/ios/ios_list.dart' show IosIconTile;
import '../../config/global_data.dart';
import '../../lang/i18n.dart';
import '../../screens/home/views/setting/catalog.dart';
import '../../screens/home/views/setting/main.dart' show buildSettingScreen, SettingScreenIds;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import 'controls.dart';

/// 设置窗口是否打开。
final ValueNotifier<bool> desktopSettingsVisible = ValueNotifier(false);

/// 打开时要切到的分页（如本地音乐页的「管理文件夹」直接打开「本地音乐」分页）。
final ValueNotifier<SettingScreenIds?> _requestedPage = ValueNotifier(null);

/// 打开设置窗口（侧边栏、⌘, / Ctrl+,、菜单栏共用）；给了 [page] 时切到该分页。
void openDesktopSettings([SettingScreenIds? page]) {
  if (page != null) {
    muselo.settingActiveId = page;
    _requestedPage.value = page;
  }
  desktopSettingsVisible.value = true;
}

/// 桌面设置窗口：浮在主窗口上的独立窗口，不占用主窗口的页面（settings.md › macOS：
/// 设置在单独的窗口里、标题随当前分页变化、重新打开时回到上次的分页）。
/// 分页较多（11 个），用左侧分页列表而不是工具栏按钮。Esc、点窗口外或关闭按钮关闭。
class DesktopSettingsWindow extends StatefulWidget {
  const DesktopSettingsWindow({super.key});
  @override
  State<DesktopSettingsWindow> createState() => _DesktopSettingsWindowState();
}

class _DesktopSettingsWindowState extends State<DesktopSettingsWindow> {
  final _modalKey = GlobalKey<MuseloModalState>();

  void _sync() => _modalKey.currentState?.setVisible(desktopSettingsVisible.value);

  @override
  void initState() {
    super.initState();
    desktopSettingsVisible.addListener(_sync);
  }

  @override
  void dispose() {
    desktopSettingsVisible.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MuseloModal(
      key: _modalKey,
      bgColor: theme.tokens.sheetScrim,
      duration: const Duration(milliseconds: 200),
      onHide: () => desktopSettingsVisible.value = false,
      child: const Center(child: MuseloStopTap(child: _SettingsPanel())),
    );
  }
}

class _SettingsPanel extends StatefulWidget {
  const _SettingsPanel();
  @override
  State<_SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<_SettingsPanel> {
  late SettingScreenIds _id = availableSettingScreens.contains(muselo.settingActiveId) ? muselo.settingActiveId : 'basic';
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _requestedPage.addListener(_onRequestedPage);
  }

  void _onRequestedPage() {
    final page = _requestedPage.value;
    if (page == null) return;
    _requestedPage.value = null; // 同一分页再次请求时也能收到通知
    if (availableSettingScreens.contains(page)) _select(page);
  }

  void _select(SettingScreenIds id) {
    if (id == _id) return;
    muselo.settingActiveId = id;
    setState(() => _id = id);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _requestedPage.removeListener(_onRequestedPage);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tokens = theme.tokens;
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 64).clamp(560.0, 820.0);
    final height = (size.height - 64).clamp(420.0, 640.0);
    final title = settingEntryOf(_id)?.title(context) ?? context.t('setting_$_id');
    final hairline = BorderSide(color: tokens.separator, width: 0.5);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      label: '${context.t('nav_setting')} – $title',
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 1)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.separator, width: 0.5),
          boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 40, offset: const Offset(0, 16))],
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            width: 210,
            decoration: BoxDecoration(color: tokens.fill, border: Border(right: hairline)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 44,
                child: Row(children: [
                  const SizedBox(width: 10),
                  DesktopIconButton(
                    label: context.t('desktop_window_close'),
                    shortcut: 'Esc',
                    size: 26,
                    onTap: () => desktopSettingsVisible.value = false,
                    child: Icon(CupertinoIcons.xmark, size: 13, color: tokens.labelSecondary),
                  ),
                ]),
              ),
              Expanded(child: _PaneList(activeId: _id, onSelect: _select)),
            ]),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border(bottom: hairline)),
                child: Semantics(
                  header: true,
                  child: MuseloText(title, size: 14, fontWeight: MuseloType.semibold, color: tokens.label, numberOfLines: 1),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: KeyedSubtree(key: ValueKey(_id), child: buildSettingScreen(_id)),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _PaneList extends StatelessWidget {
  final SettingScreenIds activeId;
  final ValueChanged<SettingScreenIds> onSelect;
  const _PaneList({required this.activeId, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      children: [
        for (final (gi, group) in settingGroups.indexed)
          if (group.entries.isNotEmpty) ...[
            if (gi > 0) const SizedBox(height: 10),
            for (final entry in group.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: DesktopHoverRegion(
                  onTap: () => onSelect(entry.id),
                  semanticLabel: entry.title(context),
                  builder: (context, hover) {
                    final active = entry.id == activeId;
                    return Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: active ? tokens.glassSelection : hover ? tokens.highlight : null,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(children: [
                        IosIconTile(entry.icon, size: 20, color: entry.color),
                        const SizedBox(width: 9),
                        Expanded(
                          child: MuseloText(
                            entry.title(context),
                            size: 14,
                            numberOfLines: 1,
                            fontWeight: active ? MuseloType.semibold : null,
                            color: tokens.label,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
          ],
      ],
    );
  }
}
