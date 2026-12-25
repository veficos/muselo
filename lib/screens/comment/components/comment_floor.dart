import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';

import '../../../components/common/image.dart';
import '../../../components/common/text.dart';
import '../../../components/ios/ios_theme.dart';
import '../../../lang/i18n.dart';
import '../../../models/types.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';
import 'comment_image.dart';
import 'comment_text.dart';
import 'comment_voice.dart';

const _defaultUser = 'assets/images/defaultUser.jpg';

/// 空实现，只为保留启动流程中的调用点。原版在这里采样尺寸，现在尺寸随主题实时计算。
void initializeCommentFloorMetrics() {}

/// 点赞数的紧凑写法：中文为 1.2万、3.4亿（繁体用萬、億），其他语言为 12.3K、1.2M。无法解析时原样输出。
String formatLikedCount(dynamic raw, String locale) {
  final n = raw is num ? raw : num.tryParse(raw?.toString() ?? '');
  if (n == null) return raw?.toString() ?? '';
  String trim(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  if (locale.startsWith('zh')) {
    if (n >= 100000000) return '${trim(n / 100000000)}${locale == 'zh_tw' ? '億' : '亿'}';
    if (n >= 10000) return '${trim(n / 10000)}${locale == 'zh_tw' ? '萬' : '万'}';
    return '${n.toInt()}';
  }
  if (n >= 1000000) return '${trim(n / 1000000)}M';
  if (n >= 1000) return '${trim(n / 1000)}K';
  return '${n.toInt()}';
}

/// 一条评论：头像、昵称、时间与属地、点赞数、正文、语音、图片，以及嵌在卡片里的回复。
/// [isLast] 为 true 时不画底部分隔线。
class CommentFloor extends StatefulWidget {
  final Map<String, dynamic> comment;
  final bool isLast;

  /// 回复卡片里的精简样式：小头像、不显示时间属地与分隔线、不再嵌套回复。
  final bool compact;
  const CommentFloor({super.key, required this.comment, this.isLast = false, this.compact = false});
  @override
  State<CommentFloor> createState() => _CommentFloorState();
}

class _CommentFloorState extends State<CommentFloor> {
  bool _isAvatarError = false;
  double _imageWidth = 0;

  void _onImageLayout(Rect layout) {
    if (!mounted || layout.width == _imageWidth) return;
    setState(() => _imageWidth = layout.width);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final locale = I18nScope.of(context).locale;
    final comment = widget.comment;
    final compact = widget.compact;
    final avatarSize = scaleSizeW(compact ? 24 : 36);
    final gap = scaleSizeW(compact ? 8 : 12);
    final images = (comment['images'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
    final avatar = comment['avatar']?.toString();
    final location = comment['location']?.toString();
    final reply = compact ? const <Map<String, dynamic>>[] : asMapList(comment['reply']);
    final time = comment['timeStr']?.toString() ?? '';
    final text = comment['text']?.toString() ?? '';
    final voice = commentVoiceOf(comment);
    final meta = [
      if (time.isNotEmpty) time,
      if (location != null && location.isNotEmpty) context.t('location', {'location': location}),
    ].join(' · ');

    final header = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MuseloText(
            comment['userName']?.toString() ?? '',
            size: compact ? MuseloType.ptLabel : MuseloType.ptSubhead,
            fontWeight: MuseloType.semibold,
            color: compact ? theme.tokens.labelSecondary : theme.tokens.label,
            numberOfLines: 1,
          ),
          if (meta.isNotEmpty && !compact) ...[
            SizedBox(height: scaleSizeH(2)),
            MuseloText(meta, size: MuseloType.ptCaption, color: theme.tokens.labelTertiary, numberOfLines: 1),
          ],
        ]),
      ),
      if (comment['likedCount'] != null) _LikeBadge(count: formatLikedCount(comment['likedCount'], locale), compact: compact),
    ]);

    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header,
      // 纯语音评论没有文字，只显示语音条，不留空行。
      if (text.isNotEmpty || voice == null) CommentText(text: text, compact: compact),
      if (voice != null) CommentVoice(url: voice.url, duration: voice.duration, compact: compact),
      if (images.isNotEmpty)
        CommentImageLayout(
          onLayout: _onImageLayout,
          child: Padding(
            padding: EdgeInsets.only(top: scaleSizeH(8)),
            child: Wrap(spacing: scaleSizeW(6), runSpacing: scaleSizeW(6), children: [
              for (final url in images) CommentImage(url: url, maxWidth: _imageWidth),
            ]),
          ),
        ),
      if (reply.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(top: scaleSizeH(10)),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: theme.tokens.fill,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(12)))),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(scaleSizeW(10), scaleSizeH(2), scaleSizeW(10), scaleSizeH(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < reply.length; i++)
                  CommentFloor(
                    key: ValueKey('${comment['id']}_${reply[i]['id']}'),
                    comment: reply[i],
                    isLast: i == reply.length - 1,
                    compact: true,
                  ),
              ]),
            ),
          ),
        ),
    ]);

    final row = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MuseloImage(
        url: avatar != null && avatar.isNotEmpty && !_isAvatarError ? avatar : _defaultUser,
        width: avatarSize,
        height: avatarSize,
        borderRadius: BorderRadius.circular(avatarSize / 2),
        onError: (_) {
          if (mounted && !_isAvatarError) setState(() => _isAvatarError = true);
        },
      ),
      SizedBox(width: gap),
      Expanded(child: body),
    ]);

    if (compact) return Padding(padding: EdgeInsets.only(top: scaleSizeH(8)), child: row);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.symmetric(vertical: scaleSizeH(14)), child: row),
      if (!widget.isLast)
        Padding(
          padding: EdgeInsetsDirectional.only(start: avatarSize + gap),
          child: SizedBox(height: IosMetrics.hairline(context), child: ColoredBox(color: theme.tokens.separator)),
        ),
    ]);
  }
}

// 点赞数：拇指图标加紧凑数字。
class _LikeBadge extends StatelessWidget {
  final String count;
  final bool compact;
  const _LikeBadge({required this.count, required this.compact});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = theme.tokens.labelTertiary;
    return Semantics(
      label: count,
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: scaleSizeW(8), top: scaleSizeH(1)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(CupertinoIcons.hand_thumbsup, size: scaleSizeW(compact ? 11 : 13), color: color),
          SizedBox(width: scaleSizeW(4)),
          MuseloText(count, size: compact ? MuseloType.ptCaption2 : MuseloType.ptLabel, color: color, numberOfLines: 1),
        ]),
      ),
    );
  }
}

/// 在布局完成后的下一帧回报子组件的位置和尺寸（相对父组件），尺寸不变时不重复回报。
///
/// 用于取得图片区域的可用宽度。图片区域被移除时，评论楼层保留最后一次回报的宽度，与原版 useLayout 的行为一致。
class CommentImageLayout extends SingleChildRenderObjectWidget {
  final ValueChanged<Rect> onLayout;
  const CommentImageLayout({super.key, required this.onLayout, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _CommentImageLayoutBox(onLayout);

  @override
  void updateRenderObject(BuildContext context, covariant _CommentImageLayoutBox renderObject) {
    renderObject.onLayout = onLayout;
  }
}

class _CommentImageLayoutBox extends RenderProxyBox {
  ValueChanged<Rect> onLayout;
  Rect? _lastLayout;
  bool _pending = false;
  _CommentImageLayoutBox(this.onLayout);

  void _reportLayout() {
    if (!attached || !hasSize) return;
    final data = parentData;
    final offset = data is BoxParentData ? data.offset : Offset.zero;
    final layout = offset & size;
    if (layout == _lastLayout) return;
    _lastLayout = layout;
    onLayout(layout);
  }

  @override
  void performLayout() {
    super.performLayout();
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      _reportLayout();
    });
  }
}
