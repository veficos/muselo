import Cocoa
import FlutterMacOS

/// 应用主窗口：挂载 Flutter 视图、配置自绘标题栏，并注册本窗口用到的原生通道。
class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // 标题栏由 Flutter 自绘（lib/desktop/shell/title_bar.dart）：透明标题栏加全尺寸内容区，
    // 再挂一个空的 unified 工具栏把标题栏撑到 52pt，使红绿灯按钮垂直居中（同 Apple Music、Finder 的侧边栏窗口）。
    // 阴影、圆角、全屏和边缘缩放仍由系统负责。
    self.title = "Muselo"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    let toolbar = NSToolbar(identifier: "MuseloToolbar")
    toolbar.showsBaselineSeparator = false
    self.toolbar = toolbar
    self.toolbarStyle = .unified
    self.isMovableByWindowBackground = false

    // 最小尺寸须与 lib/desktop/window.dart 的 minimumSize 一致。这里只决定首次启动的 1280×800 居中，
    // 之后由 Dart 端恢复上次的位置和大小。
    self.minSize = NSSize(width: 760, height: 540)
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.center()
    // 关闭时不释放窗口，配合 AppDelegate 的不退出策略：音乐继续播放，点 Dock 图标可再打开（同 Apple Music）。
    self.isReleasedWhenClosed = false

    RegisterGeneratedPlugins(registry: flutterViewController)
    DesktopLyricController.shared.attach(messenger: flutterViewController.engine.binaryMessenger)
    AccessibilityPrefs.shared.attach(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

// MARK: - 无障碍偏好

/// 向 Dart 上报系统的「降低透明度」开关（系统设置 › 辅助功能 › 显示）。
///
/// Flutter 的 MediaQuery 不提供这一项，所以由这里上报给
/// Dart（lib/utils/native_modules/accessibility_prefs.dart），玻璃材质据此退回不透明面板。
/// 通道 com.muselo.app/accessibility，协议与 iOS 插件相同：
/// - Dart 调用 getReduceTransparency，返回 Bool；
/// - 辅助显示选项变化时，原生调用 reduceTransparencyChanged(Bool)。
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
    // 文档说该通知发在 NSWorkspace 的通知中心，但部分系统版本也发到默认中心，所以两边都监听；
    // 上报的总是当前值，重复触发无害。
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

/// 桌面歌词浮窗的 AppKit 实现，对应 Dart 端 lib/desktop/lyric/desktop_lyric_overlay.dart。
///
/// 浮窗是无边框、置顶、透明、不抢焦点、在所有桌面空间都显示的 NSPanel，只显示 Dart 渲染好的歌词位图，
/// 并处理拖动、悬停、按钮点击和锁定后的鼠标穿透。通道名 muselo/desktop_lyric_window，协议以 Dart 端为准。
///
/// 坐标换算：Dart 使用以左上角为原点的逻辑坐标（与 window_manager / screen_retriever 一致），
/// AppKit 以主屏左下角为原点，进出通道时都要按主屏高度翻转 y。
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

  /// 锁定时整窗鼠标穿透；只有光标停在按钮（解锁按钮）上时暂时接收鼠标，让按钮可点。
  private func applyLocked() {
    guard let panel = panel, let view = lyricView else { return }
    if !locked {
      panel.ignoresMouseEvents = false
      return
    }
    let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
    panel.ignoresMouseEvents = !(hovered && view.button(at: point) != nil)
  }

  /// 轮询光标是否在浮窗内。锁定后收不到鼠标事件，但仍要据此显示解锁按钮，所以不能依赖 tracking area。
  private func pollHover() {
    guard let panel = panel, panel.isVisible else { return }
    let inside = NSPointInRect(NSEvent.mouseLocation, panel.frame)
    if inside != hovered {
      hovered = inside
      channel?.invokeMethod("hover", arguments: ["value": inside])
    }
    applyLocked()
  }

  /// 拖动时连续触发，防抖 400ms 后再把左上角坐标上报给 Dart。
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

/// 绘制歌词位图的视图：先画整幅 base，再把 played 按 progress 裁剪到 clip 区域叠加；
/// 按下按钮区域在松开时触发 onAction，其他位置按下则拖动窗口。
final class DesktopLyricView: NSView {
  var base: CGImage?
  var played: CGImage?
  var pixelSize = CGSize(width: 1, height: 1)
  var clip = CGRect.zero  // 单位是位图像素，原点在左上角
  var progress: CGFloat = 0
  var buttons: [(String, CGRect)] = []
  var onAction: ((String) -> Void)?
  private var pressed: String?

  override var isOpaque: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private var scale: CGSize {
    CGSize(width: bounds.width / max(1, pixelSize.width), height: bounds.height / max(1, pixelSize.height))
  }

  /// 把视图坐标（左下角原点）映射到位图像素，返回命中的按钮 id。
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
