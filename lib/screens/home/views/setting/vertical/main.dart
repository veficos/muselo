import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_tab_header.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/icon.dart';
import '../../../../../components/common/logo.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/glass/chrome_inset.dart';
import '../../../../../components/glass/glass.dart';
import '../../../../../components/ios/ios_edge_swipe_back.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/global_data.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/common/state.dart';
import '../../../../../store/version/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/hooks/index.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../catalog.dart';
import '../components/section.dart';
import '../main.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 竖屏设置页：设置首页 + 以推入动画叠在上面的二级页，支持系统返回、左边缘右滑返回与再次点按标签返回。
class Vertical extends StatefulWidget {
  const Vertical({super.key});
  @override
  State<Vertical> createState() => _VerticalState();
}

class _VerticalState extends State<Vertical> with SingleTickerProviderStateMixin {
  late final AnimationController _push = AnimationController(vsync: this);

  /// 正在显示（或正在播放退出动画）的二级页。
  SettingScreenIds? _pageId;

  /// 左边缘右滑返回进行中：转场按手指线性跟随，不套曲线。
  bool _swiping = false;

  /// 打开二级页并播放推入动画。行点按（IosRow）自带轻触反馈，这里不再额外处理。
  void _open(SettingScreenIds id) {
    muselo.settingActiveId = id;
    setState(() => _pageId = id);
    _push.duration = MuseloMotion.of(context, MuseloMotion.emphasized);
    _push.forward(from: 0);
  }

  void _close() {
    if (_pageId == null) return;
    _push.reverseDuration = MuseloMotion.of(context, MuseloMotion.exit);
    _push.reverse().whenComplete(() {
      if (mounted && _push.isDismissed) setState(() => _pageId = null);
    });
  }

  /// 从别的标签直接打开某个二级页（如首页空状态的「添加平台源」）：切标签时不播推入动画，直接显示。
  void _openDirect(SettingScreenIds id) {
    muselo.settingActiveId = id;
    setState(() => _pageId = id);
    _push.value = 1;
  }

  void _handleOpenSettingScreen(String id) {
    if (!mounted) return;
    appEvent.takePendingSettingScreen();
    _openDirect(id);
  }

  /// 再次点按「设置」标签：在二级页时退回设置首页；已在首页时不处理，交给标签页容器滚回顶部。
  void _handleReselect(TabReselect r) {
    if (r.id != 'nav_setting' || !mounted || _pageId == null || _push.status == AnimationStatus.reverse) return;
    r.handled = true;
    if (!_swiping) _close();
  }

  @override
  void initState() {
    super.initState();
    appEvent.on('openSettingScreen', _handleOpenSettingScreen);
    appEvent.on('navTabReselected', _handleReselect);
    final pending = appEvent.takePendingSettingScreen();
    if (pending != null) {
      muselo.settingActiveId = pending;
      _pageId = pending;
      _push.value = 1;
    }
  }

  // 系统返回：在二级页时退回设置首页；不在设置标签或正在退出时不处理，右滑返回进行中时吞掉。
  bool _handleBack() {
    if (_pageId == null || _push.status == AnimationStatus.reverse) return false;
    if (commonState.navActiveId != 'nav_setting') return false;
    if (_swiping) return true;
    _close();
    return true;
  }

  @override
  void dispose() {
    appEvent.off('openSettingScreen', _handleOpenSettingScreen);
    appEvent.off('navTabReselected', _handleReselect);
    _push.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _pageId;
    return BackHandler(
      onBack: _handleBack,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final curved = CurvedAnimation(parent: _push, curve: MuseloMotion.emphasizedCurve, reverseCurve: MuseloMotion.exitCurve);
        final Animation<double> t = _swiping ? _push : curved;
        return Stack(children: [
          AnimatedBuilder(
            animation: t,
            builder: (context, child) => Opacity(
              opacity: (1 - t.value).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(-w * 0.3 * t.value, 0),
                child: IgnorePointer(ignoring: page != null, child: child),
              ),
            ),
            child: _SettingRoot(onOpen: _open),
          ),
          if (page != null)
            AnimatedBuilder(
              animation: t,
              builder: (context, child) => Transform.translate(offset: Offset(w * (1 - t.value), 0), child: child),
              child: _SettingPage(key: ValueKey(page), id: page, onBack: _close),
            ),
          // 与收藏页的歌曲列表、推入的页面一致：从左边缘右滑返回设置首页
          if (page != null)
            IosEdgeSwipeBack(
              controller: _push,
              onBack: () {},
              onSettled: () {
                if (mounted && _push.isDismissed) setState(() => _pageId = null);
              },
              onDragStateChanged: (v) {
                if (mounted) setState(() => _swiping = v);
              },
            ),
        ]);
      }),
    );
  }
}

// 设置首页：大标题、应用卡片与各分组入口。
class _SettingRoot extends StatefulWidget {
  final void Function(SettingScreenIds id) onOpen;
  const _SettingRoot({required this.onOpen});
  @override
  State<_SettingRoot> createState() => _SettingRootState();
}

class _SettingRootState extends State<_SettingRoot> {
  final _edge = ScrollEdgeController();

  @override
  void dispose() {
    _edge.dispose();
    super.dispose();
  }

  void onOpen(SettingScreenIds id) => widget.onOpen(id);

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 与收藏、排行榜、搜索等一级页面相同的标题栏：固定在顶部，列表滚过时显现材质
      ScrollEdgeHeader(
        controller: _edge,
        child: Padding(
          padding: EdgeInsets.only(top: MuseloSpace.xs),
          child: IosTabHeader(title: context.t('nav_setting'), semanticLabel: context.t('nav_setting')),
        ),
      ),
      Expanded(child: ScrollEdgeBody(controller: _edge, child: _list(context))),
    ]);
  }

  // 应用卡片代替「版本」入口，所以分组里不再重复列出 version。
  Widget _list(BuildContext context) {
    return ListView(
      padding: EdgeInsets.only(bottom: MuseloSpace.xl + ChromeInset.bottomOf(context)),
      children: [
        _AppCard(
          onTap: () {
            onOpen('version');
          },
        ),
        for (final group in settingGroups)
          IosSection(
            header: context.t(group.titleKey),
            children: [
              for (final e in group.entries)
                if (e.id != 'version') _EntryRow(key: ValueKey(e.id), entry: e, onTap: () => onOpen(e.id)),
            ],
          ),
      ],
    );
  }
}

// 去掉文案中的 emoji，卡片状态文字只保留纯文本。
String _plain(String text) => text.replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]', unicode: true), '').trim();

/// 设置首页顶部的应用卡片：图标、名称、版本与更新状态（有新版本时带红点），点按进入「软件更新」。
class _AppCard extends StatelessWidget {
  final VoidCallback onTap;
  const _AppCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final logo = scaleSizeW(56);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: IosMetrics.groupInset, end: IosMetrics.groupInset, bottom: scaleSizeH(22)),
      child: VersionInfoBuilder(
        builder: (context, info) {
          // 没检查过（自动检查更新默认关闭）或正在检查时，不能显示「发现新版本」
          final checked = info.status != 'unchecked' && info.status != 'checking';
          final hasNew = checked && !info.isLatest && !info.isUnknown;
          final status = _plain(info.status == 'unchecked'
              ? context.t('version_title_unchecked')
              : info.status == 'checking'
                  ? context.t('version_title_checking')
                  : info.isLatest
                      ? context.t('version_tip_latest')
                      : info.isUnknown
                          ? context.t('version_title_unknown')
                          : context.t('version_title_new'));
          return Semantics(
            button: true,
            label: '${context.t('setting_version')}, ${'v$appVersionName'}, $status',
            excludeSemantics: true,
            child: MuseloTouchableOpacity(
              onPress: onTap,
              child: IosCard(
                child: Padding(
                  padding: EdgeInsets.all(MuseloSpace.lg),
                  child: Row(children: [
                    ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(MuseloRadius.scaled(logo * 0.24)),
                      child: SizedBox.square(dimension: logo, child: const MuseloLogo(size: 56)),
                    ),
                    SizedBox(width: MuseloSpace.lg),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        MuseloText('Muselo', size: MuseloType.ptTitle3, fontWeight: MuseloType.semibold, color: theme.tokens.label),
                        SizedBox(height: MuseloSpace.hair),
                        MuseloText('v$appVersionName · $status', size: MuseloType.ptLabel, color: theme.tokens.labelSecondary, numberOfLines: 1),
                      ]),
                    ),
                    if (hasNew)
                      Container(
                        width: scaleSizeW(8),
                        height: scaleSizeW(8),
                        margin: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
                        decoration: BoxDecoration(color: theme.tokens.destructive, shape: BoxShape.circle),
                      ),
                    MuseloIcon('chevron-right', size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme)),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// 设置首页的入口行：彩色图标块、标题与当前值摘要。
class _EntryRow extends StatelessWidget {
  final SettingEntry entry;
  final VoidCallback onTap;
  const _EntryRow({super.key, required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SettingEntrySummaryBuilder(
      entry: entry,
      builder: (context, summary) => IosRow(
        title: entry.title(context),
        value: summary,
        chevron: true,
        onTap: onTap,
        leading: IosIconTile(entry.icon, color: entry.color),
      ),
    );
  }
}

/// 设置二级页：玻璃导航栏 + 该分组的设置内容。
class _SettingPage extends StatelessWidget {
  final SettingScreenIds id;
  final VoidCallback onBack;
  const _SettingPage({super.key, required this.id, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final title = settingEntryOf(id)?.title(context) ?? context.t('setting_$id');
    final barH = IosMetrics.navBar + MuseloSpace.sm;
    return Stack(children: [
      // 内容从导航栏下方渐显：顶部被玻璃栏覆盖的部分用渐变遮罩淡出。
      Positioned.fill(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0x00000000), Color(0x00000000), Color(0xFF000000)],
            stops: [0, (barH * 0.8) / rect.height, (barH + MuseloSpace.sm) / rect.height],
          ).createShader(rect),
          child: SingleChildScrollView(
            padding: EdgeInsets.only(top: barH + MuseloSpace.sm, bottom: MuseloSpace.xl + ChromeInset.bottomOf(context)),
            child: SettingPageTitleScope(title: title, child: buildSettingScreen(id)),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: barH,
        child: GlassLayer(
          // 与 IosNavBar 一致：左侧圆形返回键，标题（Headline）在整条栏上居中，两侧对称留出 44pt 触控区
          child: Stack(children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm + IosMetrics.touchTarget + MuseloSpace.xs),
                child: Center(
                  child: Semantics(
                    header: true,
                    child: MuseloText(title, size: IosType.ptHeadline, fontWeight: IosType.semibold, color: IosColors.label(theme), numberOfLines: 1, textAlign: TextAlign.center),
                  ),
                ),
              ),
            ),
            Positioned(
              left: MuseloSpace.sm,
              top: 0,
              bottom: 0,
              child: Center(
                child: GlassIconButton('chevron-left', shadow: false, onPress: onBack, semanticLabel: context.t('back')),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}
