import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // 音乐播放器的习惯：关掉窗口后应用继续在后台播放，从 Dock 或 ⌘Q 退出。
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // 点 Dock 图标时重新显示主窗口（关闭或隐藏后）。桌面歌词面板一直可见，不能按 hasVisibleWindows 判断。
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    for window in sender.windows where window is MainFlutterWindow {
      if window.isMiniaturized { window.deminiaturize(self) }
      if !window.isVisible { window.makeKeyAndOrderFront(self) }
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
