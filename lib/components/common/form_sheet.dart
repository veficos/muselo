import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../glass/glass.dart';
import '../ios/ios_nav_bar.dart';
import '../ios/ios_sheet.dart';
import '../ios/ios_theme.dart';
import 'dialog.dart';
import 'text.dart';

/// 多字段表单 sheet（iOS 写法）：标题栏左侧「取消」、右侧加粗的主要操作（完成 / 保存）。
/// 没有右上角关闭叉，也没有底部并排的胶囊按钮——确认与取消都在标题栏上，内容区只放表单。
/// 外观（grabber、玻璃面板、PC 上的居中面板）沿用 [MuseloDialog]。
///
/// 只用于真正的多字段表单；简单确认用 showIosAlert / confirmDialog，输入单个名称用 showIosTextPrompt。
class MuseloFormSheet extends StatefulWidget {
  final String title;
  final Widget child;

  /// 主要操作的文字，应写明具体动作（如「保存」「排序」）。
  final String confirmText;

  /// 为 null 时主要操作不可用（例如必填项为空、正在保存）。
  final VoidCallback? onConfirm;

  /// 点「取消」时调用，之后 sheet 自动关闭。
  final VoidCallback? onCancel;

  /// sheet 关闭后调用（无论以何种方式关闭）。
  final VoidCallback? onHide;

  /// 能否下拉 / 点遮罩 / 按返回键关闭；有未保存输入时应传 false，只能点「取消」放弃。
  final bool bgHide;

  /// 表单内容宽度；为 null 时铺满 sheet。
  final double? width;

  const MuseloFormSheet({
    super.key,
    required this.title,
    required this.child,
    required this.confirmText,
    this.onConfirm,
    this.onCancel,
    this.onHide,
    this.bgHide = true,
    this.width,
  });

  @override
  State<MuseloFormSheet> createState() => MuseloFormSheetState();
}

class MuseloFormSheetState extends State<MuseloFormSheet> {
  final _dialogKey = GlobalKey<MuseloDialogState>();

  void setVisible(bool visible) => _dialogKey.currentState?.setVisible(visible);

  void _handleCancel() {
    widget.onCancel?.call();
    setVisible(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final width = widget.width;
    return MuseloDialog(
      key: _dialogKey,
      onHide: widget.onHide,
      bgHide: widget.bgHide,
      keyHide: widget.bgHide,
      closeBtn: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 标题栏：取消（前导）· 标题（居中，不随两侧按钮宽度偏移）· 主要操作（尾随、加粗）。
          SizedBox(
            height: IosSheetHeader.height,
            child: Stack(children: [
              Positioned.fill(
                left: IosMetrics.touchTarget * 2,
                right: IosMetrics.touchTarget * 2,
                child: Center(
                  child: Semantics(
                    header: true,
                    child: MuseloText(
                      widget.title,
                      size: IosType.ptHeadline,
                      fontWeight: IosType.semibold,
                      color: MuseloGlass.foreground(theme),
                      numberOfLines: 1,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: scaleSizeW(4),
                top: 0,
                bottom: 0,
                child: Center(child: IosBarTextButton(context.t('cancel'), onPress: _handleCancel)),
              ),
              PositionedDirectional(
                end: scaleSizeW(4),
                top: 0,
                bottom: 0,
                child: Center(child: IosBarTextButton(widget.confirmText, primary: true, onPress: widget.onConfirm)),
              ),
            ]),
          ),
          Flexible(child: width == null ? widget.child : Center(child: SizedBox(width: width, child: widget.child))),
        ],
      ),
    );
  }
}
