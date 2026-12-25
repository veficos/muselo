import '../../utils/system_bar_insets.dart';
import 'package:flutter/widgets.dart';

import '../../store/common/hook.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../glass/glass.dart';
import '../ios/ios_sheet.dart';
import '../ios/ios_theme.dart';
import '../../desktop/shell/modal_panel.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'modal.dart';
import '../../theme/tokens/tokens.dart';

/// 弹出面板：[position] 取 'bottom'（默认，可下拉关闭的底部 sheet）、'top'、'left'、'right'。
/// 统一的 grabber、居中标题与关闭按钮、遮罩；桌面端无论 position 都显示为居中面板。
/// 显隐由 [MuseloPopupState.setVisible] 控制。需要固定高度时用 [MuseloDialog]。
class MuseloPopup extends StatefulWidget {
  final Widget child;
  final VoidCallback? onHide;
  final bool keyHide;
  final bool bgHide;
  final bool closeBtn;
  final String position;
  final String title;

  /// 顶部 / 底部 sheet 的最大宽度；横屏或大屏时居中，不铺满整个宽度。桌面面板宽度默认 560。
  final double? maxWidth;

  /// 玻璃着色量。内容密集的 sheet 用更厚的材质（接近 iOS 的 thick material），避免底下内容透出干扰阅读。
  final double tintAmount;
  const MuseloPopup({
    super.key,
    required this.child,
    this.onHide,
    this.keyHide = true,
    this.bgHide = true,
    this.closeBtn = true,
    this.position = 'bottom',
    this.title = '',
    this.maxWidth,
    this.tintAmount = GlassPanel.tintAmount,
  });

  @override
  State<MuseloPopup> createState() => MuseloPopupState();
}

class MuseloPopupState extends State<MuseloPopup> {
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
      child: isDesktopPlatform
          // PC：不论 position，一律是居中面板（与设置窗口同形态，关闭按钮与窗口关闭按钮同侧）。
          ? MuseloStopTap(
              child: DesktopModalPanel(
                title: widget.title,
                onClose: widget.closeBtn ? () => setVisible(false) : null,
                width: widget.maxWidth ?? 560,
                child: widget.child,
              ),
            )
          : StatusbarHeightBuilder(builder: (context, statusBarHeight) {
        final mq = MediaQuery.of(context);
        final size = mq.size;
        final isVertical = widget.position == 'top' || widget.position == 'bottom';
        final header = IosSheetHeader(title: widget.title, onClose: widget.closeBtn ? () => setVisible(false) : null);
        // 只有底部 sheet 才带 grabber；是否真的画出来还取决于能否拖动，见 IosSheetDrag.grabber。
        final grabber = widget.position == 'bottom' ? IosSheetDrag.grabber() : null;
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IosSheetDrag.handle(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (grabber != null) grabber, header])),
            Flexible(child: widget.child),
            SizedBox(height: scaleSizeH(8)),
          ],
        );
        final gap = scaleSizeW(8);
        var panelWidth = size.width - gap * 2;
        final maxWidth = widget.maxWidth;
        if (maxWidth != null && panelWidth > maxWidth) panelWidth = maxWidth;
        final panel = Padding(
          padding: EdgeInsetsDirectional.only(
            start: gap,
            end: gap,
            bottom: gap,
            top: widget.position == 'bottom' ? gap : statusBarHeight + gap,
          ),
          child: MuseloStopTap(
            child: ConstrainedBox(
              constraints: isVertical
                  ? BoxConstraints(minWidth: panelWidth, maxWidth: panelWidth, maxHeight: size.height * 0.78, minHeight: size.height * 0.2)
                  : BoxConstraints(minWidth: size.width * 0.45, maxWidth: size.width * 0.78),
              child: GlassSurface(
                radius: IosMetrics.sheetRadius,
                tintAmount: widget.tintAmount,
                ownLayer: true,
                child: isVertical ? content : IntrinsicWidth(child: content),
              ),
            ),
          ),
        );
        final bottomPanel = SafeArea(top: false, minimum: EdgeInsets.only(bottom: scaleSizeH(2)), child: panel);
        final aligned = switch (widget.position) {
          'top' => Align(alignment: Alignment.topCenter, child: panel),
          'left' => Align(alignment: Alignment.centerLeft, child: SizedBox(height: double.infinity, child: panel)),
          'right' => Align(alignment: Alignment.centerRight, child: SizedBox(height: double.infinity, child: panel)),
          _ => Align(alignment: Alignment.bottomCenter, child: IosSheetRise(child: IosSheetDrag(onDismiss: widget.bgHide ? () => setVisible(false) : null, child: bottomPanel))),
        };
        return Padding(padding: EdgeInsets.only(bottom: keyboardOverlap(context)), child: aligned);
      }),
    );
  }
}
