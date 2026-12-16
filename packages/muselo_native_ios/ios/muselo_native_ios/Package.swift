// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "muselo_native_ios",
    platforms: [.iOS("13.0")],
    products: [.library(name: "muselo-native-ios", targets: ["muselo_native_ios"])],
    targets: [.target(name: "muselo_native_ios")]
)
