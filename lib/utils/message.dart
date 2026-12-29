/// 网络请求失败时的提示文案；request.dart 用这些文案作为错误信息，调用方据此判断失败类型。
class RequestMsg {
  static const unachievable = '接口无法访问';
  static const timeout = '请求超时';
  static const notConnectNetwork = '无法连接到服务器';
  static const cancelRequest = '取消http请求';
  static const tooManyRequests = '服务器繁忙';
}
