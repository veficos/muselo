/// Muselo 的 Linux 占位实现：不注册任何 web view 平台实现。
/// Linux 上 InAppWebView 不可用，调用方须先检查 [supportsInAppWebView]（lib/utils/platform_features.dart）。
class LinuxInAppWebViewPlatform {
  static void registerWith() {}
}
