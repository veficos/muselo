import 'package:flutter/widgets.dart';

import '../../../../../components/common/view_border.dart';
import '../../../../../components/ios/ios_theme.dart';

import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../main.dart';
import 'nav_list.dart';
import '../../../../../components/glass/chrome_inset.dart';

class Horizontal extends StatefulWidget {
  const Horizontal({super.key});
  @override
  State<Horizontal> createState() => _HorizontalState();
}

class _HorizontalState extends State<Horizontal> {
  final _mainKey = GlobalKey<MainState>();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final borderColor = IosColors.separator(theme);
    final hairline = IosMetrics.hairline(context);
    return Container(
      decoration: BoxDecoration(border: MuseloViewBorder(density: View.of(context).devicePixelRatio, top: BorderSide(color: borderColor, width: hairline))),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            width: constraints.maxWidth * 0.22,
            decoration: BoxDecoration(border: MuseloViewBorder(density: View.of(context).devicePixelRatio, right: BorderSide(color: borderColor, width: hairline))),
            child: NavList(onChangeId: (id) => _mainKey.currentState?.setActiveId(id)),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(scaleSizeW(15), scaleSizeH(15), scaleSizeW(15), scaleSizeH(15) + ChromeInset.bottomOf(context)),
                child: Main(key: _mainKey),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
