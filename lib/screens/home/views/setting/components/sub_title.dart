import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';

class SubTitle extends StatelessWidget {
  final String title;
  final String? footer;
  final List<Widget> children;
  const SubTitle({super.key, required this.title, required this.children, this.footer});

  @override
  Widget build(BuildContext context) {
    if (!IosCard.isInside(context)) {
      return IosSection(header: title, footer: footer, children: children);
    }
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: IosMetrics.rowInset, end: IosMetrics.rowInset, top: scaleSizeH(11), bottom: scaleSizeH(5)),
          child: Semantics(
            header: true,
            child: MuseloText(title, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
          ),
        ),
        ...children,
      ],
    );
  }
}
