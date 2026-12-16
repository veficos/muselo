import AVKit
import Flutter
import UIKit

/// 播放详情里的音频输出选择按钮（AirPlay、蓝牙、扬声器）：系统的 AVRoutePickerView。
/// Dart 侧见 lib/components/player/route_picker.dart（viewType: muselo/routePicker）。
/// 创建参数：tint / activeTint 为 ARGB32 整数。
/// 放在插件里而不是 AppDelegate：xcross 构建生成自己的 Runner，不编译 AppDelegate.swift。
final class RoutePickerViewFactory: NSObject, FlutterPlatformViewFactory {
    static let viewType = "muselo/routePicker"

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        RoutePickerPlatformView(frame: frame, arguments: args)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
}

final class RoutePickerPlatformView: NSObject, FlutterPlatformView {
    private let picker: AVRoutePickerView

    init(frame: CGRect, arguments args: Any?) {
        picker = AVRoutePickerView(frame: frame)
        picker.backgroundColor = .clear
        // 音乐播放器：路由列表以音频设备为主
        picker.prioritizesVideoDevices = false
        if let params = args as? [String: Any] {
            if let tint = (params["tint"] as? NSNumber)?.uint32Value {
                picker.tintColor = UIColor(argb: tint)
            }
            if let active = (params["activeTint"] as? NSNumber)?.uint32Value {
                picker.activeTintColor = UIColor(argb: active)
            }
        }
        super.init()
    }

    func view() -> UIView { picker }
}

private extension UIColor {
    convenience init(argb: UInt32) {
        self.init(
            red: CGFloat((argb >> 16) & 0xFF) / 255,
            green: CGFloat((argb >> 8) & 0xFF) / 255,
            blue: CGFloat(argb & 0xFF) / 255,
            alpha: CGFloat((argb >> 24) & 0xFF) / 255
        )
    }
}
