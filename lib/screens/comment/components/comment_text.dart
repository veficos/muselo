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

// 折叠阈值：计算长度超过 _subTextLimit 才折叠，折叠后显示到 _textLimit 处。
const _textLimit = 160;
const _subTextLimit = _textLimit * 1.2;

/// 评论正文：方括号表情换成 emoji，可选中复制；过长时折叠并提供「展开/收起」。
class CommentText extends StatefulWidget {
  final String text;

  /// 回复卡片里使用较小字号。
  final bool compact;
  const CommentText({super.key, required this.text, this.compact = false});
  @override
  State<CommentText> createState() => _CommentTextState();
}

class _CommentTextState extends State<CommentText> {
  bool _show = false;

  // 返回折叠时的截断位置，不需要折叠时返回 0。换行按占位计长（每个换行 20，连续空行每多一行再加 24），
  // 避免空行很多的评论不折叠却占满屏幕。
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

  // 方括号表情（[难顶]、[呲牙]…）在显示前换成 emoji，截断长度也按替换后的文字计算。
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
    // 不能从中间截断 emoji 的 UTF-16 代理对。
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
