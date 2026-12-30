// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "hyper_native",
  platforms: [.iOS("13.0")],
  products: [.library(name: "hyper-native", targets: ["hyper_native"])],
  targets: [.target(name: "hyper_native")]
)
