import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/common/view_measurement.dart' show ViewMeasurementRoot;
import '../../components/ios/ios_list.dart' show IosIconTile;
import '../../config/global_data.dart';
import '../../lang/i18n.dart';
import '../../screens/home/views/setting/catalog.dart';
import '../../screens/home/views/setting/main.dart' show buildSettingScreen, SettingScreenIds;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart' show setDesktopSpText;
import 'controls.dart';
import 'modal_panel.dart';

/// 设置窗口是否打开。
final ValueNotifier<bool> desktopSettingsVisible = ValueNotifier(false);

/// 打开时要切到的分页（如本地音乐页的「管理文件夹」直接打开「本地音乐」分页）。
final ValueNotifier<SettingScreenIds?> _requestedPage = ValueNotifier(null);

/// 设置窗口的键盘焦点范围：判断它是不是当前「活动窗口」（红绿灯是否着色、⌘W 关哪个）。
final FocusScopeNode _settingsScope = FocusScopeNode(debugLabel: 'DesktopSettingsWindow');

/// 本次运行里设置窗口左上角的位置（相对主窗口）；为 null 时居中。拖动标题栏后记住，下次打开仍在原处；
/// 不写进设置——系统的设置窗口重启后也回到默认位置。
Offset? _sessionPosition;

/// 打开设置窗口（侧边栏、⌘, / Ctrl+,、菜单栏共用）；给了 [page] 时切到该分页。已打开时把焦点交给它。
void openDesktopSettings([SettingScreenIds? page]) {
  if (page != null) {
    muselo.settingActiveId = page;
    _requestedPage.value = page;
  }
  if (desktopSettingsVisible.value) _settingsScope.requestFocus();
  desktopSettingsVisible.value = true;
}

/// 关闭设置窗口。
void closeDesktopSettings() => desktopSettingsVisible.value = false;

/// 设置窗口打开且拿着键盘焦点（是活动窗口）时关闭它并返回 true。菜单栏「文件 › 关闭窗口」（⌘W）先问它：
/// macOS 的菜单快捷键由原生菜单截获，到不了面板里的 Shortcuts，所以由菜单动作转过来。
bool closeFocusedDesktopSettings() {
  if (!desktopSettingsVisible.value || !_settingsScope.hasFocus) return false;
  closeDesktopSettings();
  return true;
}

class _CloseSettingsIntent extends Intent {
  const _CloseSettingsIntent();
}

/// 桌面设置窗口：浮在主窗口上的非模态面板，行为尽量接近一个独立的设置窗口
/// （settings.md › macOS：设置在单独的窗口里、标题随当前分页变化、重新打开时回到上次的分页）。
///
/// Flutter 的多窗口要第二个引擎、拿不到应用状态，所以不开原生窗口，而是画在根 Overlay 上，但按窗口的方式工作：
/// - 不遮暗主窗口、点面板外不关闭；面板外的区域照常可以点按、滚动（只有面板本身参与命中测试）；
/// - 按住标题栏（右侧标题与左侧分页列表顶部）拖动可在主窗口内移动，本次运行记住位置；
/// - 关闭按钮、Esc、⌘W / Ctrl+W 关闭（键盘焦点在面板里时）；点面板任意处把焦点交回面板；
/// - macOS：左侧分页列表 + 右侧内容（与系统设置一致），左上角是红绿灯样式的关闭按钮，面板不是活动窗口时变灰；
///   Windows / Linux：关闭按钮在右上角，与主窗口的关闭按钮同侧（controls.dart › desktopCloseLeading）。
class DesktopSettingsWindow extends StatefulWidget {
  const DesktopSettingsWindow({super.key});
  @override
  State<DesktopSettingsWindow> createState() => _DesktopSettingsWindowState();
}

class _DesktopSettingsWindowState extends State<DesktopSettingsWindow> {
  final _portal = OverlayPortalController();

  void _sync() {
    if (!mounted) return;
    if (desktopSettingsVisible.value) {
      // 已经显示时 show() 把它提到其它浮层之上。
      _portal.show();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (desktopSettingsVisible.value) _settingsScope.requestFocus();
      });
    } else if (_portal.isShowing) {
      _portal.hide();
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    desktopSettingsVisible.addListener(_sync);
    if (desktopSettingsVisible.value) WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    desktopSettingsVisible.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
        overlayLocation: OverlayChildLocation.rootOverlay,
        controller: _portal,
        overlayChildBuilder: (context) => const _SettingsOverlay(),
        child: const SizedBox.shrink(),
      );
}

/// 面板在主窗口里的定位与拖动。只铺面板自身大小，面板外的点按落到下面的应用上。
class _SettingsOverlay extends StatefulWidget {
  const _SettingsOverlay();
  @override
  State<_SettingsOverlay> createState() => _SettingsOverlayState();
}

class _SettingsOverlayState extends State<_SettingsOverlay> {
  /// 拖动中的位置（未夹到窗口内）；松手后夹好写进 [_sessionPosition]。
  Offset? _dragPosition;

  static Offset _clamp(Offset p, Size panel, Size window) => Offset(
        p.dx.clamp(0.0, (window.width - panel.width).clamp(0.0, double.infinity)),
        p.dy.clamp(0.0, (window.height - panel.height).clamp(0.0, double.infinity)),
      );

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    // 大小随主窗口收放（面板在主窗口里，不能比它大）。
    final panel = Size((window.width - 64).clamp(560.0, 820.0), (window.height - 64).clamp(420.0, 640.0));
    final centered = Offset((window.width - panel.width) / 2, (window.height - panel.height) / 2);
    final position = _clamp(_dragPosition ?? _sessionPosition ?? centered, panel, window);
    return Stack(children: [
      Positioned(
        left: position.dx,
        top: position.dy,
        width: panel.width,
        height: panel.height,
        child: ViewMeasurementRoot(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MuseloMotion.of(context, MuseloMotion.fast),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
            ),
            child: _SettingsPanel(
              onDrag: (delta) => setState(() => _dragPosition = (_dragPosition ?? position) + delta),
              onDragEnd: () => setState(() {
                if (_dragPosition != null) _sessionPosition = _clamp(_dragPosition!, panel, window);
                _dragPosition = null;
              }),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _SettingsPanel extends StatefulWidget {
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDragEnd;
  const _SettingsPanel({required this.onDrag, required this.onDragEnd});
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
    _settingsScope.addListener(_onFocus);
  }

  void _onRequestedPage() {
    final page = _requestedPage.value;
    if (page == null) return;
    _requestedPage.value = null; // 同一分页再次请求时也能收到通知
    if (availableSettingScreens.contains(page)) _select(page);
  }

  /// 焦点进出面板：红绿灯在活动 / 非活动之间切换。
  void _onFocus() {
    if (mounted) setState(() {});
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
    _settingsScope.removeListener(_onFocus);
    _scroll.dispose();
    super.dispose();
  }

  /// 标题栏区域：按住拖动移动面板。
  Widget _draggable(Widget child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanUpdate: (d) => widget.onDrag(d.delta),
        onPanEnd: (_) => widget.onDragEnd(),
        onPanCancel: widget.onDragEnd,
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tokens = theme.tokens;
    final title = settingEntryOf(_id)?.title(context) ?? context.t('setting_$_id');
    final hairline = BorderSide(color: tokens.separator, width: 0.5);
    final active = _settingsScope.hasFocus;
    final isMac = isMacDesktop;
    final shortcuts = <ShortcutActivator, Intent>{
      const SingleActivator(LogicalKeyboardKey.escape): const _CloseSettingsIntent(),
      SingleActivator(LogicalKeyboardKey.keyW, meta: isMac, control: !isMac): const _CloseSettingsIntent(),
    };
    // Shortcuts / Actions 包在 FocusScope 外面：面板里没有可聚焦的子节点时主焦点就是 scope 本身，
    // 按键从 scope 往上冒泡，放在 scope 里面的 Shortcuts（它自己的 Focus 是 scope 的子节点）收不到 Esc。
    return Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: {_CloseSettingsIntent: CallbackAction<_CloseSettingsIntent>(onInvoke: (_) => closeDesktopSettings())},
        child: FocusScope(
          node: _settingsScope,
          child: Listener(
            // 点面板任意处：焦点回到面板（成为活动窗口），Esc / ⌘W 才作用于它。
            onPointerDown: (_) {
              if (!_settingsScope.hasFocus) _settingsScope.requestFocus();
            },
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              namesRoute: true,
              label: '${context.t('nav_setting')} – $title',
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: DesktopModalPanel.decoration(context),
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    width: 210,
                    decoration: BoxDecoration(color: tokens.fill, border: Border(right: hairline)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      // 分页列表顶部也是标题栏的一部分（可拖动）。macOS 的关闭按钮在这里——窗口红绿灯的位置。
                      _draggable(SizedBox(
                        height: DesktopPanelHeader.height,
                        child: desktopCloseLeading
                            ? Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.only(start: 20),
                                  child: _TrafficLights(active: active, onClose: closeDesktopSettings),
                                ),
                              )
                            : null,
                      )),
                      Expanded(child: _PaneList(activeId: _id, onSelect: _select)),
                    ]),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _draggable(_TitleBar(title: title, onClose: desktopCloseLeading ? null : closeDesktopSettings)),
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
            ),
          ),
        ),
      ),
    );
  }
}

/// 内容区的标题栏：标题是当前分页名（macOS 设置窗口的标题随分页变化），13pt 半粗；
/// Windows / Linux 的关闭按钮在右端，与主窗口关闭按钮同侧。
class _TitleBar extends StatelessWidget {
  final String title;
  final VoidCallback? onClose;
  const _TitleBar({required this.title, this.onClose});

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final close = onClose;
    return Container(
      height: DesktopPanelHeader.height,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
      child: Stack(children: [
        Positioned.fill(
          left: 52,
          right: 52,
          child: Center(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: setDesktopSpText(13), fontWeight: MuseloType.semibold, color: tokens.label),
              ),
            ),
          ),
        ),
        if (close != null) PositionedDirectional(end: 10, top: 0, bottom: 0, child: Center(child: DesktopCloseButton(onTap: close))),
      ]),
    );
  }
}

/// macOS 窗口的红绿灯：12pt 圆点、间隔 8pt，与主窗口的系统按钮同样式、同位置（离左缘 20pt）。
/// 设置面板不能最小化或缩放，黄、绿两个按钮和系统里不可用的按钮一样显示为灰色；
/// 悬停在按钮组上时可用的关闭按钮显示 ×；面板不是活动窗口（焦点在主窗口）时三个都变灰。
class _TrafficLights extends StatefulWidget {
  final bool active;
  final VoidCallback onClose;
  const _TrafficLights({required this.active, required this.onClose});
  @override
  State<_TrafficLights> createState() => _TrafficLightsState();
}

class _TrafficLightsState extends State<_TrafficLights> {
  bool _hover = false;
  bool _pressed = false;

  static const _red = Color(0xFFFF5F57);
  static const _redPressed = Color(0xFFBF4942);

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final inactive = tokens.labelTertiary.withValues(alpha: tokens.labelTertiary.a * 0.6);
    Widget dot(Color color, {Widget? glyph}) => Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x1F000000), width: 0.5),
          ),
          alignment: Alignment.center,
          child: glyph,
        );
    final lit = widget.active || _hover;
    final close = Semantics(
      button: true,
      label: context.t('desktop_window_close'),
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onClose,
        child: dot(
          !lit ? inactive : _pressed ? _redPressed : _red,
          glyph: _hover ? CustomPaint(size: const Size(6, 6), painter: _CrossPainter()) : null,
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        close,
        const SizedBox(width: 8),
        ExcludeSemantics(child: dot(inactive)),
        const SizedBox(width: 8),
        ExcludeSemantics(child: dot(inactive)),
      ]),
    );
  }
}

/// 关闭按钮悬停时的 ×（系统红绿灯里的深红色细叉）。
class _CrossPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF4D0000)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset.zero, Offset(size.width, size.height), p);
    canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), p);
  }

  @override
  bool shouldRepaint(_CrossPainter old) => false;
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
                          // 桌面 pt：分页名 13（macOS 侧边栏正文），不走手机 → 桌面字号曲线。
                          child: MuseloText(
                            entry.title(context),
                            numberOfLines: 1,
                            fontWeight: active ? MuseloType.semibold : null,
                            color: tokens.label,
                            style: TextStyle(fontSize: setDesktopSpText(13)),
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
