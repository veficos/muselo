import 'package:muselo/components/common/rich_text.dart';
import '../../../utils/native_text.dart';
import '../../../config/legacy_values.dart';
import 'package:flutter/material.dart';

import '../../../components/common/button.dart';
import '../../../components/common/text.dart';
import '../../../lang/i18n.dart';
import '../../../theme/theme.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../theme/tokens/tokens.dart';
import '../emoticons.dart';

const _textLimit = 160;
const _subTextLimit = _textLimit * 1.2;

class CommentText extends StatefulWidget {
  final String text;

  /// 回复卡片里的精简字号。
  final bool compact;
  const CommentText({super.key, required this.text, this.compact = false});
  @override
  State<CommentText> createState() => _CommentTextState();
}

class _CommentTextState extends State<CommentText> {
  bool _show = false;

  int _computeLength(String text) {
    var count = 0;
    var bCount = 0;
    var subLength = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '\n') {
        count += bCount * 24 + 20;
        bCount++;
      } else {
        count++;
        if (legacyTrim(char).isNotEmpty && bCount != 0) bCount = 0;
      }
      if (subLength == 0 && count > _textLimit) subLength = i;
      if (count >= _subTextLimit) return subLength;
    }
    return 0;
  }

  // 方括号表情（[难顶]、[呲牙]…）显示前换成 emoji，截断长度也按换完的文字算
  late String _text = replaceCommentEmoticons(widget.text);

  @override
  void didUpdateWidget(CommentText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _text = replaceCommentEmoticons(widget.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final text = _text;
    var length = _computeLength(text);
    // 别把 emoji 的代理对从中间截断
    if (length > 0 && (text.codeUnitAt(length - 1) & 0xFC00) == 0xD800) length--;
    final fontSize = setSpText(widget.compact ? 14 : 16);
    Widget textWidget(String t, {bool ellipsis = false}) => Padding(
      padding: EdgeInsets.only(top: scaleSizeH(widget.compact ? 3 : 6)),
      child: MuseloRichText.selectable(
        TextSpan(
          children: [
            TextSpan(text: nativeText(t)),
            if (ellipsis)
              TextSpan(
                text: ' …',
                style: TextStyle(color: theme.tokens.labelSecondary),
              ),
          ],
        ),
        style: TextStyle(fontSize: fontSize, height: 1.45, color: theme.tokens.label),
      ),
    );
    if (length == 0) return textWidget(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _show ? textWidget(text) : textWidget(text.substring(0, length), ellipsis: true),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MuseloTouchableOpacity(
            activeOpacity: 0.4,
            onPress: () => setState(() => _show = !_show),
            child: Padding(
              padding: EdgeInsets.only(top: scaleSizeH(4)),
              child: MuseloText(
                _show ? i18n.t('comment_hide_text') : i18n.t('comment_show_text'),
                size: MuseloType.ptText,
                fontWeight: MuseloType.semibold,
                color: theme.tokens.accent,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
