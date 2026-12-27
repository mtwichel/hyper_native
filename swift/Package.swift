// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "HyperNative",
  // macOS is here so the tests run without a simulator. The views are iOS only.
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [.library(name: "HyperNative", targets: ["HyperNative"])],
  targets: [
    .target(name: "HyperNative"),
    .testTarget(name: "HyperNativeTests", dependencies: ["HyperNative"]),
  ]
)
