import AVKit
import Flutter
import UIKit

/// 播放详情页的音频输出选择按钮（AirPlay、蓝牙、扬声器），以 platform view 嵌入系统 AVRoutePickerView。
///
/// Dart 端见 lib/components/player/route_picker.dart，viewType 为 muselo/routePicker；
/// 创建参数 tint / activeTint 是 ARGB32 整数。
/// 之所以放在插件而非 AppDelegate：xcross 构建会生成自己的 Runner，不编译 AppDelegate.swift。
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
        // 音乐播放器只关心音频设备，路由列表不优先显示视频设备。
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
