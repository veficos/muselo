import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // 按音乐播放器的惯例，关闭最后一个窗口不退出，音乐继续播放；退出走 Dock 菜单或 ⌘Q。
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // 点击 Dock 图标时把已关闭或最小化的主窗口重新显示出来。不能依据 hasVisibleWindows 判断，
  // 因为桌面歌词面板可能一直可见，会让它恒为 true。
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
