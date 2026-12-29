import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;

import '../lang/i18n.dart';
import '../utils/legacy_string.dart';
import '../utils/legacy_undefined.dart';
import '../store/setting/hook.dart';
import '../utils/pixel_ratio.dart';
import 'common/button.dart';
import 'ios/ios_pull_down_menu.dart';
import 'common/menu.dart';
import 'common/text.dart';
import 'glass/glass.dart';
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';

/// 读取设置 `common.sourceNameType`（平台名称风格）并交给 [builder]。
///
/// 设置值按旧 JS 语义转成字符串（缺失时为 'undefined'），因为调用方都把它直接拼进 i18n key 模板中。
class SourceNameTypeBuilder extends StatelessWidget {
  const SourceNameTypeBuilder({super.key, required this.builder});
  final Widget Function(BuildContext, String) builder;

  @override
  Widget build(BuildContext context) => SettingBuilder(
    builder: (context, settings) => builder(
      context,
      legacyString(legacyProperty(settings, 'common.sourceNameType')),
    ),
  );
}

/// 把平台 id 列表转成带本地化名称的菜单项（对应旧版 useSourceListI18n）。
List<MuseloMenuItem> sourceListI18n(
  BuildContext context,
  List<String> list,
  String sourceNameType,
) => [
  for (final s in list) MuseloMenuItem(s, context.t('source_${sourceNameType}_$s')),
];

/// 平台选择器：默认是玻璃胶囊（平台名 + 向下箭头），轻点在下方展开下拉菜单（iOS pop-up button）。
///
/// 平台列表与当前平台由父组件通过 [SourceSelectorState.setSourceList] 推送；用户切换时回调 [onSourceChange]。
class SourceSelector extends StatefulWidget {
  final void Function(String source) onSourceChange;

  /// 大标题样式（首页）：平台名作为页面标题，后跟一个小的向下箭头，没有底板。
  final bool title;
  const SourceSelector({super.key, required this.onSourceChange, this.title = false});
  @override
  State<SourceSelector> createState() => SourceSelectorState();
}

class SourceSelectorState extends State<SourceSelector> {
  List<String> _list = [];
  dynamic _source = 'kw';
  List<String>? _translatedList;
  String? _translatedNameType, _translatedLocale;
  List<MuseloMenuItem> _menus = [];

  /// 本地化后的菜单项缓存，平台列表、名称风格或语言变化时才重新生成。
  List<MuseloMenuItem> _translatedMenus(BuildContext context, String nameType) {
    final locale = I18nScope.of(context).locale;
    if (!identical(_translatedList, _list) ||
        _translatedNameType != nameType ||
        _translatedLocale != locale) {
      _menus = sourceListI18n(context, _list, nameType);
      _translatedList = _list;
      _translatedNameType = nameType;
      _translatedLocale = locale;
    }
    return _menus;
  }

  void setSourceList(List<String> list, dynamic activeSource) {
    if (!mounted) return;
    setState(() {
      _list = list;
      _source = activeSource;
    });
  }

  /// 从平台名（标题或玻璃胶囊）下方展开下拉菜单，当前平台打勾；选择了不同平台时回调并更新显示。
  Future<void> _showMenu(BuildContext context, String sourceNameType) async {
    final menus = _translatedMenus(context, sourceNameType);
    if (menus.isEmpty) return;
    final action = await showIosPullDownMenu<String>(
      context: context,
      sections: [
        IosMenuSection([
          for (final m in menus) IosMenuItem(m.action, m.label, checked: legacyJsonEqual(_source, m.action)),
        ]),
      ],
    );
    if (action == null || !mounted) return;
    if (legacyJsonEqual(_source, action)) return;
    widget.onSourceChange(action);
    setState(() => _source = action);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.title) {
      return SourceNameTypeBuilder(
        builder: (context, sourceNameType) {
          final theme = context.theme;
          return Semantics(
            button: true,
            child: MuseloTouchableOpacity(
              activeOpacity: 0.5,
              onPress: () => _showMenu(context, sourceNameType),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: MuseloText(
                    context.t('source_${sourceNameType}_${legacyString(_source)}'),
                    numberOfLines: 1,
                    // 桌面上与其他一级页面的大标题同号（26pt）。
                    size: isDesktopPlatform ? MuseloType.ptDisplay : MuseloType.ptTitle2,
                    fontWeight: MuseloType.bold,
                    color: theme.tokens.label,
                  ),
                ),
                SizedBox(width: MuseloSpace.xs + 1),
                // 与 IosTabHeader 的标题菜单箭头一致：与标题同色、略小，不着主题色。
                ExcludeSemantics(child: Icon(CupertinoIcons.chevron_down, size: scaleSizeW(13), color: theme.tokens.label)),
              ]),
            ),
          );
        },
      );
    }
    return SourceNameTypeBuilder(
      builder: (context, sourceNameType) => Semantics(
        button: true,
        child: GlassPressable(
          onPress: () => _showMenu(context, sourceNameType),
          builder: (context, pressed) => _pill(context, sourceNameType, pressed),
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, String sourceNameType, bool pressed) {
    final theme = context.theme;
    final h = scaleSizeH(34);
    // 胶囊外观 34pt，点按区补到 44pt（HIG 最小点按目标）：外层 GlassPressable 是 opaque 的，
    // 撑开的透明边距同样可点。桌面用鼠标操作，不补。
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: isDesktopPlatform ? 0 : MuseloSize.touchTarget),
      child: Center(
      child: GlassSurface(
        radius: h / 2,
        shadow: false,
        child: SizedBox(
          height: h,
          child: GlassPressContent(
            pressed: pressed,
            shape: const StadiumBorder(),
            child: Padding(
            padding: EdgeInsetsDirectional.only(start: MuseloSpace.md + 2, end: MuseloSpace.md),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              MuseloText(
                context.t('source_${sourceNameType}_${legacyString(_source)}'),
                numberOfLines: 1,
                size: MuseloType.ptLabel,
                fontWeight: MuseloType.semibold,
                color: theme.tokens.label,
              ),
              SizedBox(width: MuseloSpace.xs),
              ExcludeSemantics(child: Icon(CupertinoIcons.chevron_down, size: scaleSizeW(13), color: theme.tokens.labelSecondary)),
            ]),
          ),
          ),
        ),
      ),
      ),
    );
  }
}
