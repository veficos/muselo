import 'package:flutter/widgets.dart';

import '../../components/ios/ios_nav_bar.dart';
import '../../components/page_content.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../utils/pixel_ratio.dart';
import 'adapters.dart';
import 'body.dart';

/// 单一类别的源管理独立页面，从「外观 › 主题管理」、均衡器页等处推入，内容与设置 › 源管理的对应分段相同。
class SourceManageScreen extends StatefulWidget {
  final String componentId;
  final SourceKind kind;
  const SourceManageScreen({super.key, required this.componentId, required this.kind});

  @override
  State<SourceManageScreen> createState() => _SourceManageScreenState();
}

class _SourceManageScreenState extends State<SourceManageScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(
            title: widget.kind.name(context),
            onBack: () => navigations.pop(widget.componentId),
            busy: _busy,
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40)),
              children: [
                SourceManageBody(
                  kind: widget.kind,
                  componentId: widget.componentId,
                  onBusyChanged: (b) {
                    if (mounted && b != _busy) setState(() => _busy = b);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
