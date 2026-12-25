import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../components/common/input.dart';
import '../../../lang/i18n.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';

/// iOS 风格搜索框（UISearchBar 样式）：36pt 高的胶囊填充框、左侧放大镜、次级色占位符，
/// 有内容时右侧显示触控尺寸的清除按钮。
///
/// 搜索页、我的列表内搜索、歌单标签搜索共用这一外观。
class HomeSearchField extends StatelessWidget {
  final TextEditingController controller;
  final GlobalKey<MuseloInputState>? inputKey;
  final String placeholder;
  final dynamic value;
  final Iterable<String>? autofillHints;
  final TextInputAction? returnKeyType;

  /// 透传给输入框自身的清除回调（例如读屏触发的清除）。
  final VoidCallback? onClearText;
  final ValueChanged<String>? onChangeText;
  final ValueChanged<String>? onSubmitEditing;
  final VoidCallback? onFocus;
  final VoidCallback? onBlur;

  /// 点击右侧清除按钮时调用；由调用方负责清空内容并通知搜索。
  final VoidCallback onClear;

  const HomeSearchField({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onClear,
    this.inputKey,
    this.value,
    this.autofillHints,
    this.returnKeyType,
    this.onClearText,
    this.onChangeText,
    this.onSubmitEditing,
    this.onFocus,
    this.onBlur,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // 桌面端放在 52pt 高的窗口顶栏里，高度与工具栏控件同一档。
    final h = isDesktopPlatform ? 32.0 : scaleSizeH(36);
    return Stack(alignment: AlignmentDirectional.centerStart, children: [
      MuseloInput(
        key: inputKey,
        height: h,
        size: 16,
        controller: controller,
        value: value,
        backgroundColor: c.searchField,
        placeholderColor: c.labelSecondary,
        borderRadius: BorderRadius.circular(h / 2),
        padding: EdgeInsetsDirectional.only(start: MuseloSpace.md + scaleSizeW(MuseloIconSize.sm) + MuseloSpace.xs, end: MuseloSize.touchTarget),
        autofillHints: autofillHints,
        placeholder: placeholder,
        returnKeyType: returnKeyType,
        onChangeText: onChangeText,
        onFocus: onFocus,
        onBlur: onBlur,
        onSubmitEditing: onSubmitEditing,
        onClearText: onClearText,
      ),
      Positioned(
        right: 0,
        top: 0,
        bottom: 0,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, v, _) => v.text.isEmpty
              ? const SizedBox.shrink()
              : Semantics(
                  button: true,
                  label: context.t('search_history_clear'),
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClear,
                    child: SizedBox(
                      width: MuseloSize.touchTarget,
                      child: Center(child: Icon(CupertinoIcons.xmark_circle_fill, size: scaleSizeW(17), color: c.labelTertiary)),
                    ),
                  ),
                ),
        ),
      ),
      Positioned(
        left: MuseloSpace.md,
        child: IgnorePointer(
          child: ExcludeSemantics(child: Icon(CupertinoIcons.search, size: scaleSizeW(MuseloIconSize.sm + 3), color: c.labelSecondary)),
        ),
      ),
    ]);
  }
}
