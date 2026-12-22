import 'dart:ffi';

/// Windows：立即结束本进程（TerminateProcess），不再走引擎关闭与各 DLL 卸载。
///
/// 正常退出时窗口消失后进程还要释放播放器、关闭 Flutter 引擎并卸载 libmpv 等 DLL，可能拖上好几秒甚至卡住；
/// 这期间仍留在屏幕上的本进程窗口（例如桌面歌词）不再处理消息，鼠标移上去就一直转圈。
/// 退出前须已存好数据并移除托盘图标（进程被结束后托盘里会留下失效的图标）。失败返回 false。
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
