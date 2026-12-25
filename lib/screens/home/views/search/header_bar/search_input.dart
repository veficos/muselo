import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/input.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import '../../../components/search_field.dart';
import '../../../../../core/common.dart' show setNavActiveId;
import '../../../../../desktop/shell/desktop_navigation.dart' show consumeDesktopSearchFocus, desktopSearchFocusRequest;
import '../../../../../store/common/state.dart';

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

  String get text => _controller.text;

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
        autofillHints: const <String>[],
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

/// 搜索页登记给顶栏搜索框的回调（桌面）。
class DesktopSearchHandlers {
  final void Function(String text) onChange;
  final void Function(String text) onSubmit;
  final VoidCallback onBlur;
  final VoidCallback onTouch;
  const DesktopSearchHandlers({required this.onChange, required this.onSubmit, required this.onBlur, required this.onTouch});
}

/// 桌面版只有一个搜索框，在窗口顶栏里（网易云音乐、Apple Music 的位置），任何页面都能直接输入。
/// 搜索页不再自带输入框：输入与提交经这里转给搜索页；搜索页还没打开时先切过去，挂载后补发最后一次输入。
class DesktopSearchBridge {
  DesktopSearchBridge._();

  /// 顶栏里的 [SearchInput]。
  static final key = GlobalKey<SearchInputState>();
  static DesktopSearchHandlers? _handlers;
  static String? _pendingChange;
  static String? _pendingSubmit;

  static void attach(DesktopSearchHandlers h) {
    _handlers = h;
    final change = _pendingChange;
    final submit = _pendingSubmit;
    _pendingChange = null;
    _pendingSubmit = null;
    if (submit == null && change == null) return;
    // attach 在搜索页 initState（构建阶段）里调用；补发会回写顶栏输入框的 setState，推到下一帧再发
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(_handlers, h)) return;
      if (submit != null) {
        h.onSubmit(submit);
      } else {
        h.onChange(change!);
      }
    });
  }

  static void detach(DesktopSearchHandlers h) {
    if (identical(_handlers, h)) _handlers = null;
  }

  static bool _ensurePage() {
    if (commonState.navActiveId == 'nav_search' && _handlers != null) return true;
    setNavActiveId('nav_search');
    return false;
  }

  static void change(String text) {
    if (text.isEmpty && commonState.navActiveId != 'nav_search') return;
    if (_ensurePage()) {
      _handlers!.onChange(text);
    } else {
      _pendingChange = text;
    }
  }

  static void submit(String text) {
    if (text.isEmpty && commonState.navActiveId != 'nav_search') return;
    if (_ensurePage()) {
      _handlers!.onSubmit(text);
    } else {
      _pendingSubmit = text;
    }
  }

  static void blurred() => _handlers?.onBlur();
  static void touched() => _handlers?.onTouch();
}
