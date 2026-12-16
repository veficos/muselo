import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../glass/glass.dart';
import '../ios/ios_theme.dart';
import 'dialog.dart';
import 'text.dart';
import '../../theme/tokens/tokens.dart';

class MuseloConfirmAlert extends StatefulWidget {
  final VoidCallback? onCancel;
  final VoidCallback? onHide;
  final VoidCallback? onConfirm;
  final bool keyHide;
  final bool bgHide;
  final bool closeBtn;
  final String title;
  final String text;
  final String cancelText;
  final String confirmText;
  final bool showConfirm;
  final bool disabledConfirm;
  final bool reverseBtn;

  /// 自定义内容（替代 text）
  final Widget? child;

  /// 透传给 MuseloDialog 的宽度（内容不支持 intrinsic 尺寸时使用）
  final double? width;

  const MuseloConfirmAlert({
    super.key,
    this.onCancel,
    this.onHide,
    this.onConfirm,
    this.keyHide = true,
    this.bgHide = true,
    this.closeBtn = false,
    this.title = '',
    this.text = '',
    this.cancelText = '',
    this.confirmText = '',
    this.showConfirm = true,
    this.disabledConfirm = false,
    this.reverseBtn = false,
    this.child,
    this.width,
  });

  @override
  State<MuseloConfirmAlert> createState() => MuseloConfirmAlertState();
}

class MuseloConfirmAlertState extends State<MuseloConfirmAlert> {
  final _dialogKey = GlobalKey<MuseloDialogState>();

  void setVisible(bool visible) => _dialogKey.currentState?.setVisible(visible);

  void _handleCancel() {
    widget.onCancel?.call();
    _dialogKey.currentState?.setVisible(false);
  }

  @override
  Widget build(BuildContext context) {
    return MuseloDialog(
      key: _dialogKey,
      onHide: widget.onHide,
      keyHide: widget.keyHide,
      bgHide: widget.bgHide,
      closeBtn: widget.closeBtn,
      title: widget.title,
      width: widget.width,
      child: Builder(builder: (context) {
        final rev = widget.reverseBtn;
        // 取消为普通按钮、确定为主要按钮；形状、填充与字重跟随主题脚本的 buttons。
        Widget btn(String text, VoidCallback? onPress, {bool disabled = false, bool primary = false}) => Expanded(
              child: GlassPillButton(
                text,
                primary: primary,
                expand: true,
                disabled: disabled,
                height: MuseloSize.ptCompactButton + 6,
                padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm),
                onPress: onPress,
              ),
            );
        final cancel = btn(widget.cancelText.isNotEmpty ? widget.cancelText : context.t('cancel'), _handleCancel);
        final confirm = widget.showConfirm
            ? btn(widget.confirmText.isNotEmpty ? widget.confirmText : context.t('confirm'), widget.onConfirm ?? () {}, disabled: widget.disabledConfirm, primary: true)
            : null;
        // iOS：取消在左、主要操作在右；reverseBtn 保留原来的对调
        final btns = [cancel, if (confirm != null) ...[SizedBox(width: MuseloSpace.md), confirm]];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: Padding(
                padding: EdgeInsets.only(top: MuseloSpace.sm, bottom: MuseloSpace.xl),
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: IosMetrics.rowInset),
                  child: widget.child ?? MuseloText(widget.text),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: MuseloSpace.md, start: IosMetrics.rowInset, end: IosMetrics.rowInset),
              child: Row(
                textDirection: rev ? TextDirection.rtl : TextDirection.ltr,
                children: btns,
              ),
            ),
          ],
        );
      }),
    );
  }
}
