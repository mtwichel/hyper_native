// swift-tools-version: 6.0
// At the top of the repository because Swift packages are installed from there.
import PackageDescription

let package = Package(
  name: "HyperNative",
  // macOS is here so the tests run without a simulator. The views are iOS only.
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [.library(name: "HyperNative", targets: ["HyperNative"])],
  targets: [
    .target(name: "HyperNative", path: "swift/Sources/HyperNative"),
    .testTarget(name: "HyperNativeTests", dependencies: ["HyperNative"], path: "swift/Tests/HyperNativeTests"),
  ]
)
