// swift-tools-version: 6.0
// At the top of the repository because Swift packages are installed from there.
import PackageDescription

let package = Package(
  name: "HyperNative",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "HyperNative", targets: ["HyperNative"]),
    // Apart, so that only an app with a map carries it.
    .library(name: "HyperNativeMap", targets: ["HyperNativeMap"]),
  ],
  targets: [
    .target(name: "HyperNative", path: "swift/Sources/HyperNative"),
    .target(name: "HyperNativeMap", dependencies: ["HyperNative"], path: "map/swift/Sources"),
    .testTarget(name: "HyperNativeTests", dependencies: ["HyperNative"], path: "swift/Tests/HyperNativeTests"),
    .testTarget(name: "HyperNativeMapTests", dependencies: ["HyperNativeMap"], path: "map/swift/Tests"),
  ]
)
