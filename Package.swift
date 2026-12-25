// swift-tools-version: 5.9
import PackageDescription

// A test harness for the exact sources used by both Xcode targets.
// The installable macOS widget is built by LeafturnWidget.xcodeproj.
let package = Package(
    name: "LeafturnWidgetModel",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LeafturnCore", path: "Shared"),
        .testTarget(name: "LeafturnCoreTests", dependencies: ["LeafturnCore"], path: "Tests")
    ]
)
