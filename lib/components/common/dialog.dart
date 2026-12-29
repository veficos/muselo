import '../../utils/system_bar_insets.dart';
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../glass/glass.dart';
import '../ios/ios_sheet.dart';
import '../ios/ios_theme.dart';
import '../../desktop/shell/modal_panel.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'modal.dart';
import '../../theme/tokens/tokens.dart';

/// 底部 sheet，外观与 [MuseloPopup] 一致（grabber、居中标题与关闭按钮、下拉关闭、同一遮罩）；
/// 区别是可指定固定高度（[height] / [heightFactor]）与内容宽度。
///
/// 桌面端改为居中面板。显隐通过 [MuseloDialogState.setVisible] 控制。
class MuseloDialog extends StatefulWidget {
  final Widget child;
  final VoidCallback? onHide;
  final bool keyHide;
  final bool bgHide;
  final bool closeBtn;
  final String title;
  final double? height;
  final double? heightFactor;

  /// 内容宽度；为 null 时铺满 sheet（iOS sheet 总是撑满宽度，大屏上限为 [_maxWidth]）。
  final double? width;
  const MuseloDialog({
    super.key,
    required this.child,
    this.onHide,
    this.keyHide = true,
    this.bgHide = true,
    this.closeBtn = true,
    this.title = '',
    this.height,
    this.heightFactor,
    this.width,
  });

  @override
  State<MuseloDialog> createState() => MuseloDialogState();
}

/// 横屏 / 平板上 sheet 不铺满整屏，宽度上限。
const double _maxWidth = 640;

class MuseloDialogState extends State<MuseloDialog> {
  final _modalKey = GlobalKey<MuseloModalState>();

  void setVisible(bool visible) => _modalKey.currentState?.setVisible(visible);

  @override
  Widget build(BuildContext context) {
    return MuseloModal(
      key: _modalKey,
      onHide: widget.onHide,
      keyHide: widget.keyHide,
      bgHide: widget.bgHide,
      bgColor: context.theme.tokens.sheetScrim,
      child: Builder(
        builder: (context) {
          final size = MediaQuery.sizeOf(context);
          final height = widget.height ?? (widget.heightFactor != null ? size.height * widget.heightFactor! : null);
          if (isDesktopPlatform) {
            // 桌面端用居中面板（与设置窗口同形态，关闭按钮与窗口关闭按钮同侧），不用底部 sheet。
            return MuseloStopTap(
              child: DesktopModalPanel(
                title: widget.title,
                onClose: widget.closeBtn ? () => setVisible(false) : null,
                width: _maxWidth,
                height: height,
                child: widget.width == null ? widget.child : Center(child: SizedBox(width: widget.width, child: widget.child)),
              ),
            );
          }
          final gap = MuseloSpace.sm;
          final panelWidth = (size.width - gap * 2).clamp(0.0, _maxWidth).toDouble();
          final keyboard = keyboardOverlap(context);
          final maxH = size.height * 0.88 - keyboard;
          final body = Column(
            mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IosSheetDrag.handle(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // grabber 只在 sheet 能拖动时有意义；bgHide 为 false 时 onDismiss 为空，拖不动。
                  IosSheetDrag.grabber(),
                  IosSheetHeader(title: widget.title, onClose: widget.closeBtn ? () => setVisible(false) : null),
                ]),
              ),
              Flexible(
                fit: height == null ? FlexFit.loose : FlexFit.tight,
                child: widget.width == null ? widget.child : Center(child: SizedBox(width: widget.width, child: widget.child)),
              ),
              SizedBox(height: scaleSizeH(6)),
            ],
          );
          return Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                minimum: EdgeInsets.only(bottom: gap),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gap),
                  child: MuseloStopTap(
                    child: IosSheetRise(
                      child: IosSheetDrag(
                        onDismiss: widget.bgHide ? () => setVisible(false) : null,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: panelWidth,
                            maxWidth: panelWidth,
                            maxHeight: maxH < scaleSizeH(160) ? scaleSizeH(160) : maxH,
                          ),
                          child: GlassSurface(
                            radius: IosMetrics.sheetRadius,
                            tintAmount: GlassPanel.tintAmount,
                            ownLayer: true,
                            child: SizedBox(height: height, child: body),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
