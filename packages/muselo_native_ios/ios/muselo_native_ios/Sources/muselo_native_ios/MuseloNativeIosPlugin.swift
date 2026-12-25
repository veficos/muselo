import AVFoundation
import AudioToolbox
import Flutter
import Foundation
import UIKit
import UserNotifications

/// iOS 原生桥：用与 Android 端同名的通道（com.muselo.app/ 前缀）实现 Dart 侧需要的系统能力，
/// 让 Dart 代码不必区分平台。Android 专有或 iOS 做不到的调用返回占位值、空操作或 unsupported 错误。
///
/// 通道参数大多是位置参数数组（call.arguments as [Any]），与 Android 端约定一致。
public class MuseloNativeIosPlugin: NSObject, FlutterPlugin {
    private let prefix = "com.muselo.app/"
    private var utilsEvents: EventSink?
    private var intentEvents: EventSink?
    private var lyricEvents: EventSink?
    private var appStateChannel: FlutterMethodChannel?
    private var appState = "active"
    // 首次进入前台后置 1，对应 Android 端 Activity 就绪代数；iOS 只有一个 Activity 等价物，不会继续递增。
    private var activityGeneration = 0
    private var initialURL: String?
    private var listeningWindowSize = false
    private var lastWindowSize: CGSize = .zero
    // 读取本地音频标签和封面可能较慢，放到串行后台队列，结果回主线程交给 FlutterResult。
    private let metadataQueue = DispatchQueue(label: "muselo.localMediaMetadata")
    private var documentImport: DocumentImport?
    private var accessibilityPrefs: AccessibilityPrefs?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = MuseloNativeIosPlugin()
        let messenger = registrar.messenger()
        for name in ["utils", "lyricDesktop", "locale", "intent", "exceptionHandler", "localMediaMetadata"] {
            let channel = FlutterMethodChannel(name: instance.prefix + name, binaryMessenger: messenger)
            registrar.addMethodCallDelegate(instance, channel: channel)
        }
        let appState = FlutterMethodChannel(name: instance.prefix + "appState", binaryMessenger: messenger)
        registrar.addMethodCallDelegate(instance, channel: appState)
        instance.appStateChannel = appState
        let documentImport = FlutterMethodChannel(name: instance.prefix + "documentImport", binaryMessenger: messenger)
        registrar.addMethodCallDelegate(instance, channel: documentImport)
        instance.documentImport = DocumentImport(channel: documentImport)
        // 系统无障碍偏好（降低透明度）：Dart 端 lib/utils/native_modules/accessibility_prefs.dart
        instance.accessibilityPrefs = AccessibilityPrefs(
            channel: FlutterMethodChannel(name: instance.prefix + "accessibility", binaryMessenger: messenger))

        instance.utilsEvents = EventSink(name: instance.prefix + "utils_event", messenger: messenger)
        instance.intentEvents = EventSink(name: instance.prefix + "intent_event", messenger: messenger)
        instance.lyricEvents = EventSink(name: instance.prefix + "lyricDesktop_event", messenger: messenger)
        // 播放详情页的 AirPlay / 音频输出选择按钮（platform view）。
        registrar.register(RoutePickerViewFactory(), withId: RoutePickerViewFactory.viewType)
        registrar.addApplicationDelegate(instance)
        instance.observeApplication()
    }

    // MARK: - Dispatch

    /// 所有方法通道共用一个分发入口；方法名在各通道之间不重名。
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [Any] ?? []
        switch call.method {
        case "exitApp":
            result(nil)
            DispatchQueue.main.async { exit(0) }
        case "formatLogTime":
            result(formatLogTime((args.first as? NSNumber)?.doubleValue ?? 0))
        case "getSdkInt":
            result(0)
        case "getSupportedAbis":
            result(["arm64-v8a"])
        case "screenkeepAwake":
            DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = true }
            result(nil)
        case "screenUnkeepAwake":
            DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = false }
            result(nil)
        case "getWIFIIPV4Address":
            result(wifiIPv4Address())
        case "getDeviceName":
            result(UIDevice.current.name)
        case "isNotificationsEnabled":
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                let enabled = settings.authorizationStatus != .denied
                DispatchQueue.main.async { result(enabled) }
            }
        case "openNotificationPermissionActivity":
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                DispatchQueue.main.async { result(granted) }
            }
        case "shareText":
            shareText(title: args.count > 1 ? args[1] as? String : nil, text: args.count > 2 ? args[2] as? String ?? "" : "")
            result(nil)
        case "shareFiles":
            shareFiles(title: args.first as? String, paths: args.count > 2 ? args[2] as? [String] ?? [] : [])
            result(nil)
        case "getSystemLocales":
            result(systemLocale())
        case "getWindowLayoutSnapshot":
            let size = windowPixelSize()
            let scale = UIScreen.main.scale
            let screen = UIScreen.main.bounds.size
            result([
                "width": Int(screen.width * scale), "height": Int(screen.height * scale),
                "density": Double(scale), "fontScale": fontScale(),
                "frameWidth": Int(size.width), "frameHeight": Int(size.height),
            ])
        case "getStatusBarHeight":
            result(Double(statusBarHeight()))
        case "getWindowSize", "getStartupWindowSize":
            let size = windowPixelSize()
            result(["width": Int(size.width), "height": Int(size.height)])
        case "listenWindowSizeChanged":
            listeningWindowSize = true
            lastWindowSize = windowPixelSize()
            result(nil)
        case "isIgnoringBatteryOptimization", "requestIgnoreBatteryOptimization":
            result(true)
        case "installApk":
            result(FlutterError(code: "unsupported", message: "Installing APK is not supported on iOS", details: nil))

        case "lowercase":
            let values = (call.arguments as? [String: Any])?["values"] as? [[NSNumber]] ?? []
            result(values.map { units -> [Int] in
                let text = String(utf16CodeUnits: units.map { $0.uint16Value }, count: units.count)
                return text.lowercased(with: Locale(identifier: "en")).utf16.map { Int($0) }
            })
        case "casingData":
            result(["undefined": [Int](), "lowercase": [String: String]()])
        case "sort":
            result(sortOrder(call.arguments as? [String: Any] ?? [:]))

        case "getConstants":
            result(["initialAppState": appState, "initialReadyActivityGeneration": appState == "active" ? max(activityGeneration, 1) : 0])
        case "getCurrentAppState":
            result(["app_state": appState])

        case "getInitialURL":
            result(initialURL)
        case "canOpenURL":
            guard let text = args.first as? String, let url = URL(string: text) else { return result(false) }
            result(UIApplication.shared.canOpenURL(url))
        case "openURL":
            guard let text = args.first as? String, let url = URL(string: text) else {
                return result(FlutterError(code: "E_INVALID_URL", message: "Invalid URL: \(args.first ?? "")", details: nil))
            }
            UIApplication.shared.open(url, options: [:]) { ok in
                result(ok ? true : FlutterError(code: "EUNSPECIFIED", message: "Unable to open URL: \(text)", details: nil))
            }

        case "install":
            result(nil)

        case "readMetadata":
            let path = args.first as? String ?? ""
            metadataQueue.async {
                let data = self.readMetadata(path)
                DispatchQueue.main.async { result(data) }
            }
        case "readPic":
            let path = args.first as? String ?? ""
            let dir = args.count > 1 ? args[1] as? String ?? "" : ""
            metadataQueue.async {
                let pic = self.readPic(path, dir)
                DispatchQueue.main.async { result(pic) }
            }
        case "readLyric":
            let path = args.first as? String ?? ""
            let readLrc = args.count > 1 ? (args[1] as? Bool ?? true) : true
            metadataQueue.async {
                let lrc = self.readLyric(path, readLrc)
                DispatchQueue.main.async { result(lrc) }
            }
        case "pickAudio":
            documentImport?.pick(args, presenter: topViewController(), result: result)
        case "cancelImport":
            documentImport?.cancel()
            result(nil)

        case "writeMetadata", "writePic", "writeLyric":
            result(FlutterError(code: "unsupported", message: "Writing audio tags is not supported on iOS", details: nil))

        case "showDesktopLyric", "hideDesktopLyric", "play", "pause", "setLyric", "setPlaybackRate",
             "toggleTranslation", "toggleRoma", "toggleLock", "setColor", "setAlpha", "setTextSize",
             "setShowToggleAnima", "setSingleLine", "setPosition", "setMaxLineNum", "setWidth",
             "setLyricTextPosition", "setSendLyricTextEvent", "openOverlayPermissionActivity":
            result(nil)
        case "checkOverlayPermission":
            result(FlutterError(code: "unsupported", message: "Desktop lyric is not supported on iOS", details: nil))

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - 应用生命周期（appState / intent / utils 事件）

    private func observeApplication() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(orientationChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
        appState = UIApplication.shared.applicationState == .background ? "background" : "active"
        if appState == "active" { activityGeneration = 1 }
    }

    // 状态未变化时不重复通知 Dart。
    private func emitAppState(_ state: String) {
        guard state != appState else { return }
        appState = state
        appStateChannel?.invokeMethod("appStateDidChange", arguments: ["app_state": state])
    }

    @objc private func didBecomeActive() {
        if activityGeneration == 0 {
            activityGeneration = 1
            appStateChannel?.invokeMethod("appActivityReady", arguments: ["activity_generation": activityGeneration])
        }
        emitAppState("active")
        utilsEvents?.send(["name": "screen-state", "state": "ON"])
    }

    @objc private func willResignActive() { emitAppState("inactive") }

    @objc private func didEnterBackground() {
        emitAppState("background")
        utilsEvents?.send(["name": "screen-state", "state": "OFF"])
    }

    // 只有 Dart 调过 listenWindowSizeChanged 才上报。旋转通知到达时窗口尺寸还没更新，延迟 0.1s 再读，
    // 尺寸没变就不发事件。
    @objc private func orientationChanged() {
        guard listeningWindowSize else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let size = self.windowPixelSize()
            if size == self.lastWindowSize { return }
            self.lastWindowSize = size
            self.utilsEvents?.send(["name": "screen-size-changed", "width": Int(size.width), "height": Int(size.height)])
        }
    }

    public func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [AnyHashable: Any] = [:]) -> Bool {
        if let url = launchOptions[UIApplication.LaunchOptionsKey.url] as? URL { initialURL = url.absoluteString }
        return true
    }

    // 冷启动时没有 launchOptions URL 而是走这里，所以首个 URL 同时记为 initialURL。
    public func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        if initialURL == nil { initialURL = url.absoluteString }
        intentEvents?.send(["name": "url", "url": url.absoluteString])
        return true
    }

    // MARK: - utils 辅助

    private func keyWindow() -> UIWindow? {
        if #available(iOS 13.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                if let ws = scene as? UIWindowScene, let w = ws.windows.first(where: { $0.isKeyWindow }) ?? ws.windows.first { return w }
            }
        }
        return UIApplication.shared.windows.first
    }

    /// 窗口尺寸（物理像素），对应 Android 端 getWindowVisibleDisplayFrame 的语义。
    private func windowPixelSize() -> CGSize {
        let bounds = keyWindow()?.bounds ?? UIScreen.main.bounds
        let scale = UIScreen.main.scale
        return CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
    }

    private func statusBarHeight() -> CGFloat {
        if #available(iOS 13.0, *), let h = keyWindow()?.windowScene?.statusBarManager?.statusBarFrame.height, h > 0 { return h }
        return keyWindow()?.safeAreaInsets.top ?? 20
    }

    // 用 body 字号相对默认 17pt 的比例模拟 Android 的 fontScale。
    private func fontScale() -> Double {
        let body = UIFont.preferredFont(forTextStyle: .body).pointSize
        return Double(body / 17.0)
    }

    /// UtilsModule.getSystemLocales: "zh_cn", "en_us" ...
    /// 返回首选语言，格式与 Android 端一致：小写的「语言_地区」。
    /// 中文没有地区时按书写体推断：繁体（Hant）为 tw，否则 cn。
    private func systemLocale() -> String {
        guard let tag = Locale.preferredLanguages.first else { return "" }
        let locale = Locale(identifier: tag)
        let language = (locale.languageCode ?? "").lowercased()
        var country = (locale.regionCode ?? "").lowercased()
        if language == "zh" && country.isEmpty {
            let script = locale.scriptCode ?? ""
            country = script == "Hant" ? "tw" : "cn"
        }
        return country.isEmpty ? language : "\(language)_\(country)"
    }

    /// 按当前区域格式化日志时间（日期 + 精确到秒的时间），参数是毫秒时间戳。
    private func formatLogTime(_ milliseconds: Double) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("yMdjms")
        return formatter.string(from: Date(timeIntervalSince1970: milliseconds / 1000))
    }

    // iOS 上 Wi-Fi 接口固定为 en0；取不到时返回空串。
    private func wifiIPv4Address() -> String {
        var address = ""
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "" }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            guard interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            guard name == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            address = String(cString: host)
        }
        return address
    }

    private func topViewController() -> UIViewController? {
        guard var top = keyWindow()?.rootViewController else { return nil }
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    // iPad 上 UIActivityViewController 必须有 popover 锚点，否则崩溃；这里锚在顶层视图中心且不显示箭头。
    private func shareText(title: String?, text: String) {
        DispatchQueue.main.async {
            guard let root = self.keyWindow()?.rootViewController else { return }
            var top = root
            while let presented = top.presentedViewController { top = presented }
            let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            if let title = title { controller.setValue(title, forKey: "subject") }
            if let popover = controller.popoverPresentationController {
                popover.sourceView = top.view
                popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            top.present(controller, animated: true)
        }
    }

    // 只分享真实存在的文件，一个都没有就不弹分享面板。
    private func shareFiles(title: String?, paths: [String]) {
        let urls = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        if urls.isEmpty { return }
        DispatchQueue.main.async {
            guard let root = self.keyWindow()?.rootViewController else { return }
            var top = root
            while let presented = top.presentedViewController { top = presented }
            let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
            if let title = title, !title.isEmpty { controller.setValue(title, forKey: "subject") }
            if let popover = controller.popoverPresentationController {
                popover.sourceView = top.view
                popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            top.present(controller, animated: true)
        }
    }
    /// 按区域规则对字符串排序，返回排序后各元素的原始下标。
    ///
    /// 参数可用 codeUnits（UTF-16 码元数组，避开字符串编码问题）或 values 传入；locale 为空时用当前区域。
    /// nil 排最前，相等时保持原顺序（稳定排序）。
    private func sortOrder(_ args: [String: Any]) -> [Int] {
        var values: [String?]
        if let units = args["codeUnits"] as? [Any] {
            values = units.map { item in
                guard let list = item as? [NSNumber] else { return nil }
                return String(utf16CodeUnits: list.map { $0.uint16Value }, count: list.count)
            }
        } else {
            values = (args["values"] as? [Any] ?? []).map { $0 as? String }
        }
        let tag = (args["locale"] as? String).flatMap { $0.isEmpty ? nil : $0.replacingOccurrences(of: "_", with: "-") }
        let locale = tag.map { Locale(identifier: $0) } ?? Locale.current
        let descending = args["descending"] as? Bool ?? false
        let indexed = values.enumerated().map { ($0.offset, $0.element) }
        let sorted = indexed.sorted { a, b in
            let compared: ComparisonResult
            switch (a.1, b.1) {
            case (nil, nil): compared = .orderedSame
            case (nil, _): compared = .orderedAscending
            case (_, nil): compared = .orderedDescending
            case let (l?, r?): compared = l.compare(r, options: [], range: nil, locale: locale)
            }
            if compared == .orderedSame { return a.0 < b.0 }
            return descending ? compared == .orderedDescending : compared == .orderedAscending
        }
        return sorted.map { $0.0 }
    }

    // MARK: - 本地音频元数据：iOS 用 AVFoundation 读取，Android 端用的是 jaudiotagger

    private func fileURL(_ path: String) -> URL {
        if path.hasPrefix("file://"), let url = URL(string: path) { return url }
        return URL(fileURLWithPath: path)
    }

    private func metadataItems(_ asset: AVAsset) -> [AVMetadataItem] {
        var items = asset.commonMetadata
        for format in asset.availableMetadataFormats { items += asset.metadata(forFormat: format) }
        return items
    }

    // 依次尝试各格式的标识符，最后退回 common key space；都没有时返回空串。
    private func firstString(_ items: [AVMetadataItem], _ ids: [AVMetadataIdentifier], common: AVMetadataKey? = nil) -> String {
        for id in ids {
            if let v = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first?.stringValue, !v.isEmpty { return v }
        }
        if let key = common, let v = AVMetadataItem.metadataItems(from: items, withKey: key, keySpace: .common).first?.stringValue { return v }
        return ""
    }

    /// 读取歌曲基本信息，字段与 Android 端一致；文件不存在时返回 nil。
    /// 无标题时用文件名；多位歌手以 NUL 分隔时换成「、」；音轨拿不到码率时用文件大小和时长估算（kbps）。
    private func readMetadata(_ path: String) -> [String: Any]? {
        let url = fileURL(path)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVURLAsset(url: url)
        let items = metadataItems(asset)
        let fileName = url.deletingPathExtension().lastPathComponent
        var name = firstString(items, [.commonIdentifierTitle, .id3MetadataTitleDescription, .iTunesMetadataSongName], common: .commonKeyTitle)
        if name.isEmpty { name = fileName }
        let singer = firstString(items, [.commonIdentifierArtist, .id3MetadataLeadPerformer, .iTunesMetadataArtist], common: .commonKeyArtist)
            .replacingOccurrences(of: "\u{0000}", with: "、")
        let album = firstString(items, [.commonIdentifierAlbumName, .id3MetadataAlbumTitle, .iTunesMetadataAlbum], common: .commonKeyAlbumName)
        let duration = CMTimeGetSeconds(asset.duration)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0
        var bitrate = ""
        var type = url.pathExtension.uppercased()
        if let track = asset.tracks(withMediaType: .audio).first {
            let rate = track.estimatedDataRate
            if rate > 0 { bitrate = String(Int((rate / 1000).rounded())) }
            if let desc = track.formatDescriptions.first {
                let sub = CMFormatDescriptionGetMediaSubType(desc as! CMFormatDescription)
                type = fourCC(sub) ?? type
            }
        }
        if bitrate.isEmpty, duration > 0 { bitrate = String(Int((size * 8 / duration / 1000).rounded())) }
        return [
            "type": type, "bitrate": bitrate,
            "interval": duration.isFinite ? Double(Int(duration)) : 0,
            "size": size, "ext": url.pathExtension.lowercased(),
            "albumName": album, "singer": singer, "name": name,
        ]
    }

    private func fourCC(_ code: FourCharCode) -> String? {
        switch code {
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE: return "AAC"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatLinearPCM: return "WAV"
        case kAudioFormatOpus: return "Opus"
        default: return nil
        }
    }

    /// 把内嵌封面写到 [dir]/<歌曲文件名>.<扩展名> 并返回路径；扩展名按图片魔数判断，默认 jpg。
    /// 没有封面或写入失败时返回空串。
    private func readPic(_ path: String, _ dir: String) -> String {
        let url = fileURL(path)
        let asset = AVURLAsset(url: url)
        let items = metadataItems(asset)
        let art = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first
            ?? AVMetadataItem.metadataItems(from: items, withKey: AVMetadataKey.commonKeyArtwork, keySpace: .common).first
        guard let data = art?.dataValue, !data.isEmpty else { return "" }
        let ext: String
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { ext = "png" }
        else if data.starts(with: [0x47, 0x49, 0x46]) { ext = "gif" }
        else if data.starts(with: [0x42, 0x4D]) { ext = "bmp" }
        else { ext = "jpg" }
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let out = URL(fileURLWithPath: dir).appendingPathComponent(url.deletingPathExtension().lastPathComponent + "." + ext)
            try data.write(to: out)
            return out.path
        } catch {
            return ""
        }
    }

    /// 读取歌词：优先同名 .lrc（先按 UTF-8，失败再按 GB18030 解码），其次是内嵌歌词。
    private func readLyric(_ path: String, _ readLrcFile: Bool) -> String {
        let url = fileURL(path)
        if readLrcFile {
            let lrc = url.deletingPathExtension().appendingPathExtension("lrc")
            if let data = try? Data(contentsOf: lrc), !data.isEmpty {
                if let text = String(data: data, encoding: .utf8) { return text }
                let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
                if let text = String(data: data, encoding: String.Encoding(rawValue: gb18030)) { return text }
            }
        }
        let asset = AVURLAsset(url: url)
        if let lyrics = asset.lyrics, !lyrics.isEmpty { return lyrics }
        let items = metadataItems(asset)
        return firstString(items, [.id3MetadataUnsynchronizedLyric, .iTunesMetadataLyrics])
    }
}

// MARK: - Accessibility

/// 向 Dart 上报系统的「降低透明度」开关（设置 › 辅助功能 › 显示与文字大小）。
///
/// Flutter 的 MediaQuery 不提供这一项，Dart 端据此让玻璃材质退回不透明面板。协议与 macOS 端相同：
/// Dart 调用 getReduceTransparency 返回 Bool；开关变化时原生调用 reduceTransparencyChanged(Bool)。
final class AccessibilityPrefs: NSObject {
    private let channel: FlutterMethodChannel

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
        channel.setMethodCallHandler { call, result in
            switch call.method {
            case "getReduceTransparency":
                result(UIAccessibility.isReduceTransparencyEnabled)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(reduceTransparencyChanged),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    }

    @objc private func reduceTransparencyChanged() {
        DispatchQueue.main.async {
            self.channel.invokeMethod("reduceTransparencyChanged", arguments: UIAccessibility.isReduceTransparencyEnabled)
        }
    }
}

/// 只有一个订阅者的 FlutterEventChannel 封装，对应 Android 端的事件通道。
/// 没有订阅者时 send 的事件直接丢弃；发送总是切回主线程。
final class EventSink: NSObject, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    private let channel: FlutterEventChannel

    init(name: String, messenger: FlutterBinaryMessenger) {
        channel = FlutterEventChannel(name: name, binaryMessenger: messenger)
        super.init()
        channel.setStreamHandler(self)
    }

    func send(_ event: [String: Any]) {
        DispatchQueue.main.async { self.sink?(event) }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }
}
