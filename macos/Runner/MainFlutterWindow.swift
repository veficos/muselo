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
    DesktopLyricController.shared.attach(messenger: flutterViewController.engine.binaryMessenger)
    AccessibilityPrefs.shared.attach(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

// MARK: - 无障碍偏好

/// 「降低透明度」（系统设置 › 辅助功能 › 显示）：Flutter 的 MediaQuery 不暴露这个开关，由这里上报给
/// Dart（lib/utils/native_modules/accessibility_prefs.dart），玻璃材质据此退回不透明面板。
/// 通道 com.muselo.app/accessibility，与 iOS 插件同一协议：Dart 调 getReduceTransparency → Bool；
/// 系统辅助显示选项变化时原生调 reduceTransparencyChanged(Bool)。
final class AccessibilityPrefs: NSObject {
  static let shared = AccessibilityPrefs()

  private var channel: FlutterMethodChannel?

  private var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.muselo.app/accessibility", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getReduceTransparency":
        result(self?.reduceTransparency ?? false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    // 这个通知按文档发在 NSWorkspace 自己的通知中心上；部分系统版本也会发到默认中心，
    // 两边都听（上报的是当前值，重复触发无副作用）。
    for center in [NSWorkspace.shared.notificationCenter, NotificationCenter.default] {
      center.addObserver(
        self, selector: #selector(displayOptionsChanged),
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
  }

  @objc private func displayOptionsChanged() {
    DispatchQueue.main.async {
      self.channel?.invokeMethod("reduceTransparencyChanged", arguments: self.reduceTransparency)
    }
  }
}

// MARK: - 桌面歌词窗

/// 桌面歌词窗（lib/desktop/lyric/desktop_lyric_overlay.dart 的原生端）：置顶、透明、不抢焦点、
/// 所有桌面空间都显示的无边框面板，显示 Dart 画好的歌词位图，处理拖动、悬停、按钮点击与锁定后的
/// 鼠标穿透。通道 muselo/desktop_lyric_window，协议见 Dart 端注释。
/// 坐标：Dart 用左上角为原点的逻辑坐标（与 window_manager / screen_retriever 一致），这里换成
/// AppKit 以主屏左下角为原点的坐标。
final class DesktopLyricController: NSObject, NSWindowDelegate {
  static let shared = DesktopLyricController()

  private var channel: FlutterMethodChannel?
  private var panel: NSPanel?
  private var lyricView: DesktopLyricView?
  private var hoverTimer: Timer?
  private var moveTimer: Timer?
  private var hovered = false
  private var locked = false

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "muselo/desktop_lyric_window", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call)
      result(nil)
    }
    self.channel = channel
  }

  private static func number(_ args: [String: Any], _ key: String, _ fallback: Double) -> Double {
    return (args[key] as? NSNumber)?.doubleValue ?? fallback
  }

  private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  private func handle(_ call: FlutterMethodCall) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "show":
      let panel = ensurePanel()
      let w = CGFloat(Self.number(args, "width", 600)), h = CGFloat(Self.number(args, "height", 120))
      let x = CGFloat(Self.number(args, "x", 0)), y = CGFloat(Self.number(args, "y", 0))
      panel.setFrame(NSRect(x: x, y: primaryHeight - y - h, width: w, height: h), display: true)
      panel.orderFrontRegardless()
      applyLocked()
      if hoverTimer == nil {
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.pollHover() }
      }
    case "hide":
      hoverTimer?.invalidate()
      hoverTimer = nil
      hovered = false
      panel?.orderOut(nil)
    case "images":
      guard let view = lyricView else { return }
      let w = Int(Self.number(args, "width", 0)), h = Int(Self.number(args, "height", 0))
      guard let base = (args["base"] as? FlutterStandardTypedData)?.data, let image = Self.image(base, w, h) else { return }
      view.base = image
      view.played = (args["played"] as? FlutterStandardTypedData).flatMap { Self.image($0.data, w, h) }
      view.pixelSize = CGSize(width: w, height: h)
      if let clip = args["clip"] as? [NSNumber], clip.count == 4 {
        view.clip = CGRect(x: clip[0].doubleValue, y: clip[1].doubleValue,
                           width: clip[2].doubleValue - clip[0].doubleValue,
                           height: clip[3].doubleValue - clip[1].doubleValue)
      }
      view.buttons = (args["buttons"] as? [[Any]] ?? []).compactMap { b -> (String, CGRect)? in
        guard b.count == 5, let id = b[0] as? String else { return nil }
        let n = b[1...].compactMap { ($0 as? NSNumber)?.doubleValue }
        guard n.count == 4 else { return nil }
        return (id, CGRect(x: n[0], y: n[1], width: n[2] - n[0], height: n[3] - n[1]))
      }
      view.progress = CGFloat(Self.number(args, "progress", Double(view.progress)))
      view.needsDisplay = true
      applyLocked()
    case "progress":
      lyricView?.progress = CGFloat(Self.number(args, "value", 0))
      lyricView?.needsDisplay = true
    case "locked":
      locked = (args["value"] as? Bool) ?? false
      applyLocked()
    default:
      break
    }
  }

  private static func image(_ data: Data, _ w: Int, _ h: Int) -> CGImage? {
    guard w > 0, h > 0, data.count >= w * h * 4, let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }

  private func ensurePanel() -> NSPanel {
    if let panel = panel { return panel }
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 120),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isMovableByWindowBackground = false
    panel.delegate = self
    let view = DesktopLyricView(frame: panel.contentLayoutRect)
    view.autoresizingMask = [.width, .height]
    view.onAction = { [weak self] id in self?.channel?.invokeMethod("action", arguments: ["id": id]) }
    panel.contentView = view
    self.panel = panel
    self.lyricView = view
    return panel
  }

  /// 锁定：整窗鼠标穿透；光标停在解锁按钮上时暂时接收鼠标，让按钮能点。
  private func applyLocked() {
    guard let panel = panel, let view = lyricView else { return }
    if !locked {
      panel.ignoresMouseEvents = false
      return
    }
    let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
    panel.ignoresMouseEvents = !(hovered && view.button(at: point) != nil)
  }

  /// 轮询光标是否在窗内：锁定后收不到鼠标事件，仍要知道（显示解锁按钮）。
  private func pollHover() {
    guard let panel = panel, panel.isVisible else { return }
    let inside = NSPointInRect(NSEvent.mouseLocation, panel.frame)
    if inside != hovered {
      hovered = inside
      channel?.invokeMethod("hover", arguments: ["value": inside])
    }
    applyLocked()
  }

  func windowDidMove(_ notification: Notification) {
    moveTimer?.invalidate()
    moveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
      guard let self = self, let frame = self.panel?.frame else { return }
      self.channel?.invokeMethod("moved", arguments: [
        "x": Double(frame.origin.x),
        "y": Double(self.primaryHeight - frame.origin.y - frame.height),
      ])
    }
  }
}

final class DesktopLyricView: NSView {
  var base: CGImage?
  var played: CGImage?
  var pixelSize = CGSize(width: 1, height: 1)
  var clip = CGRect.zero  // 位图像素，左上角原点
  var progress: CGFloat = 0
  var buttons: [(String, CGRect)] = []
  var onAction: ((String) -> Void)?
  private var pressed: String?

  override var isOpaque: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private var scale: CGSize {
    CGSize(width: bounds.width / max(1, pixelSize.width), height: bounds.height / max(1, pixelSize.height))
  }

  /// 视图坐标（左下角原点）→ 按钮 id。
  func button(at point: NSPoint) -> String? {
    let s = scale
    let px = point.x / s.width, py = (bounds.height - point.y) / s.height
    return buttons.first { $0.1.contains(CGPoint(x: px, y: py)) }?.0
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.clear(bounds)
    guard let base = base else { return }
    ctx.interpolationQuality = .high
    ctx.draw(base, in: bounds)
    if let played = played, progress > 0, clip.width > 0 {
      let s = scale
      let rect = CGRect(x: clip.minX * s.width, y: bounds.height - clip.maxY * s.height,
                        width: clip.width * s.width * progress, height: clip.height * s.height)
      ctx.saveGState()
      ctx.clip(to: rect)
      ctx.draw(played, in: bounds)
      ctx.restoreGState()
    }
  }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if let id = button(at: point) {
      pressed = id
      return
    }
    pressed = nil
    window?.performDrag(with: event)
  }

  override func mouseUp(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if let id = pressed, button(at: point) == id { onAction?(id) }
    pressed = nil
  }
}
