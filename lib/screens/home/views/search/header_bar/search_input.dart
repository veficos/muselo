import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/input.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import '../../../components/search_field.dart';
import '../../../../../desktop/shell/desktop_navigation.dart' show consumeDesktopSearchFocus, desktopSearchFocusRequest;

class SearchInput extends StatefulWidget {
  final void Function(String text) onChangeText;
  final void Function(String text) onSubmit;
  final VoidCallback onBlur;
  final VoidCallback onTouchStart;

  /// 获得/失去焦点（搜索页据此显示「取消」并收起大标题）。
  final ValueChanged<bool>? onFocusChange;
  const SearchInput({super.key, required this.onChangeText, required this.onSubmit, required this.onBlur, required this.onTouchStart, this.onFocusChange});
  @override
  State<SearchInput> createState() => SearchInputState();
}

class SearchInputState extends State<SearchInput> {
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  dynamic _text = '';

  void setText(dynamic text) {
    setState(() => _text = text);
    final nativeText = text is String ? text : '';
    if (_controller.text != nativeText) _controller.text = nativeText;
  }

  void blur() => _inputKey.currentState?.blur();

  /// 与输入框里的清除按钮相同：清空文字并以空关键词提交（回到搜索首页）。
  void clear() {
    setState(() => _text = '');
    _controller.text = '';
    widget.onChangeText('');
    widget.onSubmit('');
  }

  /// 桌面版：侧边栏搜索框或 ⌘F / Ctrl+F 进入搜索页时直接把光标放进输入框。
  void _handleFocusRequest() {
    if (!consumeDesktopSearchFocus()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputKey.currentState?.focus();
    });
  }

  @override
  void initState() {
    super.initState();
    desktopSearchFocusRequest.addListener(_handleFocusRequest);
    _handleFocusRequest();
  }

  @override
  void dispose() {
    desktopSearchFocusRequest.removeListener(_handleFocusRequest);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => widget.onTouchStart(),
      child: HomeSearchField(
        inputKey: _inputKey,
        controller: _controller,
        autofillHints: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
            ? const ['muselo.home.search.nativeEditText']
            : const <String>[],
        value: _text,
        placeholder: context.t('search_placeholder'),
        returnKeyType: TextInputAction.search,
        onChangeText: (text) {
          setState(() => _text = text);
          widget.onChangeText(legacyTrim(text));
        },
        onBlur: () {
          widget.onFocusChange?.call(false);
          widget.onBlur();
        },
        onFocus: () => widget.onFocusChange?.call(true),
        onSubmitEditing: widget.onSubmit,
        onClearText: clear,
        onClear: clear,
      ),
    );
  }
}
