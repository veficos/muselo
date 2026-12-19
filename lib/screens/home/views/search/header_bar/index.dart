import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/glass/glass.dart';
import '../../../../../components/ios/ios_tab_header.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../components/source_selector.dart';
import '../../../../../core/common.dart' show setNavActiveId;
import '../../../../../store/common/state.dart' show commonState;
import '../../../../../utils/hooks/use_back_handler.dart' show addBackHandler;
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../search_type_selector.dart';
import 'search_input.dart';

class HeaderBar extends StatefulWidget {
  final void Function(String source) onSourceChange;
  final void Function(String text) onTipSearch;
  final void Function(String text) onSearch;
  final VoidCallback onHideTipList;
  final VoidCallback onShowTipList;
  const HeaderBar({
    super.key,
    required this.onSourceChange,
    required this.onTipSearch,
    required this.onSearch,
    required this.onHideTipList,
    required this.onShowTipList,
  });
  @override
  State<HeaderBar> createState() => HeaderBarState();
}

class HeaderBarState extends State<HeaderBar> {
  final _sourceSelectorKey = GlobalKey<SourceSelectorState>();
  final _searchInputKey = GlobalKey<SearchInputState>();
  bool _focused = false;
  bool _hasText = false;

  bool get _active => _focused || _hasText;

  void setSourceList(List<String> list, dynamic source) =>
      _sourceSelectorKey.currentState?.setSourceList(list, source);

  /// 桌面版的输入框在窗口顶栏里（[DesktopSearchBridge]）。
  SearchInputState? get _input => isDesktopPlatform ? DesktopSearchBridge.key.currentState : _searchInputKey.currentState;
  late final _desktopHandlers = DesktopSearchHandlers(
    onChange: (text) {
      _setHasText(text.isNotEmpty);
      widget.onTipSearch(text);
    },
    onSubmit: (text) {
      _setHasText(text.isNotEmpty);
      widget.onSearch(text);
    },
    onBlur: () => widget.onHideTipList(),
    onTouch: () => widget.onShowTipList(),
  );

  void Function()? _removeBack;

  @override
  void initState() {
    super.initState();
    if (isDesktopPlatform) {
      DesktopSearchBridge.attach(_desktopHandlers);
    } else {
      // 手机：搜索页是从首页推进来的一层，系统返回键 / 返回手势与左上角返回键一样回到首页，
      // 而不是直接退出应用。推入的页面（歌单详情等）在导航里先出栈，轮不到这里。
      _removeBack = addBackHandler(() {
        if (commonState.navActiveId != 'nav_search') return false;
        _back();
        return true;
      });
    }
  }

  @override
  void dispose() {
    if (isDesktopPlatform) DesktopSearchBridge.detach(_desktopHandlers);
    _removeBack?.call();
    super.dispose();
  }

  /// 打开搜索页时回填上次的关键词。桌面顶栏的搜索框常驻、自己保留着文字，里面有字（可能正在输入）时不覆盖。
  void restoreText(dynamic text) {
    if (isDesktopPlatform && (_input?.text.isNotEmpty ?? false)) return;
    setText(text);
  }

  void setText(dynamic text) {
    _input?.setText(text);
    _setHasText(text is String && text.isNotEmpty);
  }

  void blur() => _input?.blur();

  void _setHasText(bool v) {
    if (v != _hasText && mounted) setState(() => _hasText = v);
  }

  void _cancel() {
    IosHaptics.light();
    blur();
    _searchInputKey.currentState?.clear();
    setState(() {
      _focused = false;
      _hasText = false;
    });
  }

  void _back() {
    blur();
    setNavActiveId('nav_songlist');
  }

  /// 桌面：一行大标题，右侧是内容类型分段与平台选择。搜索框在窗口顶栏里（[DesktopSearchBridge]）。
  Widget _buildDesktop(BuildContext context) {
    return IosTabHeader(
      title: context.t('nav_search'),
      semanticLabel: context.t('nav_search'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        const SearchTypeSelector(),
        const SizedBox(width: 10),
        SourceSelector(key: _sourceSelectorKey, onSourceChange: widget.onSourceChange),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return _buildDesktop(context);
    final theme = context.theme;
    final duration = MuseloMotion.of(context, MuseloMotion.standard);
    final gutter = MuseloSpace.gutter;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: IosMetrics.navBar,
        child: GlassLayer(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm),
            child: Row(children: [
              // 桌面版的返回在窗口标题栏里（与侧边栏导航配合），这里不再放一个。
              if (!isDesktopPlatform) GlassIconButton(
                '',
                iconData: CupertinoIcons.chevron_back,
                size: 34,
                iconSize: 15,
                shadow: false,
                semanticLabel: context.t('back'),
                onPress: _back,
              ),
              const Spacer(),
              SourceSelector(
                key: _sourceSelectorKey,
                onSourceChange: widget.onSourceChange,
              ),
              SizedBox(width: MuseloSpace.xs),
            ]),
          ),
        ),
      ),
      AnimatedSize(
        duration: duration,
        curve: MuseloMotion.standardCurve,
        alignment: AlignmentDirectional.topStart,
        child: _active
            ? const SizedBox(width: double.infinity)
            // 与收藏、排行榜等一级页面相同的标题栏
            : IosTabHeader(
                title: context.t('nav_search'),
                semanticLabel: context.t('nav_search'),
              ),
      ),
      Padding(
        padding: EdgeInsetsDirectional.only(start: gutter, top: MuseloSpace.xs),
        child: Row(children: [
          Expanded(
            child: SearchInput(
              key: _searchInputKey,
              onChangeText: (text) {
                _setHasText(text.isNotEmpty);
                widget.onTipSearch(text);
              },
              onSubmit: (text) {
                _setHasText(text.isNotEmpty);
                widget.onSearch(text);
              },
              onBlur: widget.onHideTipList,
              onTouchStart: widget.onShowTipList,
              onFocusChange: (v) {
                if (mounted && v != _focused) setState(() => _focused = v);
              },
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: MuseloMotion.standardCurve,
            alignment: AlignmentDirectional.centerStart,
            child: _active
                ? MuseloTouchableOpacity(
                    activeOpacity: 0.4,
                    onPress: _cancel,
                    child: Container(
                      height: MuseloSize.touchTarget,
                      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
                      alignment: Alignment.center,
                      child: MuseloText(context.t('cancel'), size: MuseloType.ptBody, color: IosColors.tint(theme), numberOfLines: 1),
                    ),
                  )
                : SizedBox(width: gutter, height: MuseloSize.touchTarget),
          ),
        ]),
      ),
      Padding(
        padding: EdgeInsetsDirectional.fromSTEB(gutter, MuseloSpace.xs, gutter, MuseloSpace.sm),
        child: const SearchTypeSelector(),
      ),
      SizedBox(height: scaleSizeH(2)),
    ]);
  }
}
