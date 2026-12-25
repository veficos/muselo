import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';
import 'ios_theme.dart';

/// 整页加载状态：居中的大号活动指示器，可附一行 [label] 说明。
class IosLoadingView extends StatelessWidget {
  final String? label;
  const IosLoadingView({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CupertinoActivityIndicator(radius: IosMetrics.spinnerLarge, color: IosColors.secondaryLabel(theme)),
        if (label != null) ...[
          SizedBox(height: MuseloSpace.sm),
          MuseloText(label!, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
        ],
      ]),
    );
  }
}

/// 空状态 / 错误状态（iOS ContentUnavailableView）：图标、标题、可选说明，以及可选操作按钮。
///
/// 只有 [actionLabel] 与 [onAction] 同时提供时才显示操作按钮。
class IosEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 嵌在列表中而非撑满整页时设为 true：图标与标题更小、上下留白更少，且不做整页的视觉上移。
  final bool inline;
  const IosEmptyState({super.key, required this.icon, required this.title, this.message, this.actionLabel, this.onAction, this.inline = false});

  /// 加载失败状态；提供 [onRetry] 时显示「重试」按钮。
  factory IosEmptyState.error({Key? key, String? title, String? message, VoidCallback? onRetry, bool inline = false}) => IosEmptyState(
        key: key,
        icon: CupertinoIcons.exclamationmark_circle,
        title: title ?? i18n.t('state_load_failed'),
        message: message,
        actionLabel: onRetry == null ? null : i18n.t('retry'),
        onAction: onRetry,
        inline: inline,
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final body = Padding(
      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xxl, vertical: inline ? MuseloSpace.xl : 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: scaleSizeW(inline ? 36 : 48), color: IosColors.tertiaryLabel(theme)),
        SizedBox(height: MuseloSpace.md),
        MuseloText(title, size: inline ? IosType.ptBody : IosType.ptTitle3, fontWeight: IosType.semibold, color: IosColors.label(theme), textAlign: TextAlign.center),
        if (message != null && message!.isNotEmpty) ...[
          SizedBox(height: MuseloSpace.xs),
          MuseloText(message!, size: IosType.ptSubhead, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
        ],
        if (actionLabel != null && onAction != null) ...[
          SizedBox(height: MuseloSpace.sm),
          MuseloTouchableOpacity(
            activeOpacity: 0.4,
            onPress: () {
              onAction!();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: IosMetrics.touchTarget, minWidth: IosMetrics.touchTarget),
              child: Center(
                widthFactor: 1,
                child: MuseloText(actionLabel!, size: IosType.ptBody, fontWeight: IosType.semibold, color: IosColors.tint(theme)),
              ),
            ),
          ),
        ],
      ]),
    );
    if (inline) return Center(child: body);
    return Center(child: Padding(padding: EdgeInsets.only(bottom: scaleSizeH(60)), child: body));
  }
}

/// 分页列表底部状态条，固定 56pt 高：[loading] 显示活动指示器，[error] 显示「加载失败」及可点的「重试」，
/// [end] 显示到底说明（默认文案或 [endText]）。优先级依次为 loading、error、end，都为 false 时留空。
class IosListFooter extends StatelessWidget {
  final bool loading;
  final bool end;
  final bool error;
  final VoidCallback? onRetry;
  final String? endText;
  const IosListFooter({super.key, this.loading = false, this.end = false, this.error = false, this.onRetry, this.endText});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget child;
    if (loading) {
      child = CupertinoActivityIndicator(radius: IosMetrics.spinnerSmall, color: IosColors.secondaryLabel(theme));
    } else if (error) {
      child = MuseloTouchableOpacity(
        activeOpacity: 0.4,
        onPress: onRetry == null
            ? null
            : () {
                onRetry!();
              },
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: IosMetrics.touchTarget),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            MuseloText(i18n.t('state_load_failed'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
            if (onRetry != null) ...[
              SizedBox(width: MuseloSpace.xs),
              MuseloText(i18n.t('retry'), size: IosType.ptFootnote, fontWeight: IosType.semibold, color: IosColors.tint(theme)),
            ],
          ]),
        ),
      );
    } else if (end) {
      child = MuseloText(endText ?? i18n.t('list_end'), size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme));
    } else {
      child = const SizedBox.shrink();
    }
    return SizedBox(height: scaleSizeH(56), child: Center(child: child));
  }
}
