import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // 标题栏由应用绘制（lib/desktop/shell/title_bar.dart）：透明标题栏 + 全尺寸内容，
    // 再挂一个空的统一样式工具栏，把标题栏撑到 52pt 高，系统红绿灯按钮在其中垂直居中
    // （与 Apple Music、Finder 的侧边栏窗口一致）。窗口阴影、圆角、全屏与边缘调整大小仍由系统提供。
    self.title = "Muselo"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    let toolbar = NSToolbar(identifier: "MuseloToolbar")
    toolbar.showsBaselineSeparator = false
    self.toolbar = toolbar
    self.toolbarStyle = .unified
    self.isMovableByWindowBackground = false

    // 与 lib/desktop/window.dart 的 minimumSize 一致；首次启动 1280×800 居中，之后由应用恢复上次的位置与大小。
    self.minSize = NSSize(width: 760, height: 540)
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.center()
    // 关闭窗口不退出、也不释放窗口：音乐继续播放，点 Dock 图标再打开（Apple Music 的行为）。
    self.isReleasedWhenClosed = false

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
