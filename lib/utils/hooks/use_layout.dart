import 'package:flutter/widgets.dart';

class LayoutSizeBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, Size size) builder;
  const LayoutSizeBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) => builder(context, c.biggest));
}
