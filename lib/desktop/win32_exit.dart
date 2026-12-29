import 'dart:ffi';

/// Windows：调用 TerminateProcess 立即结束本进程，跳过引擎关闭与各 DLL 卸载。失败返回 false。
///
/// 正常退出时，窗口消失后进程还要释放播放器、关闭 Flutter 引擎并卸载 libmpv 等 DLL，可能拖上好几秒甚至卡住；
/// 这期间仍在屏幕上的本进程窗口（例如桌面歌词）不再处理消息，鼠标移上去会一直转圈。
/// 调用前必须已保存好数据并移除托盘图标，否则进程被结束后托盘里会留下失效的图标。
bool terminateCurrentProcess([int exitCode = 0]) {
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final current = kernel32.lookupFunction<IntPtr Function(), int Function()>('GetCurrentProcess');
    final terminate = kernel32.lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('TerminateProcess');
    return terminate(current(), exitCode) != 0;
  } catch (_) {
    return false;
  }
}
